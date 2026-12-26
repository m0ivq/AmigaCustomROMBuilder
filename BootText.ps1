# Original optional boot text patch for the supported strap renderer.
# Dot-sourced by Build-CustomROM.ps1. All addresses are resolved from the
# relocated F8 bank. No copyrighted ROM is bundled.
function Convert-BootHex([string]$Hex) {
    [byte[]]$out = New-Object byte[] ($Hex.Length / 2)
    for ($i = 0; $i -lt $out.Length; $i++) {
        $out[$i] = [Convert]::ToByte($Hex.Substring(2 * $i, 2), 16)
    }
    return ,$out
}

function Read-BootLong([byte[]]$Bytes, [int]$Offset) {
    return ([uint64]$Bytes[$Offset] * 16777216 +
        [uint64]$Bytes[$Offset+1] * 65536 +
        [uint64]$Bytes[$Offset+2] * 256 + [uint64]$Bytes[$Offset+3])
}

function Get-BootSum([byte[]]$Bytes) {
    [uint64]$sum = 0
    for ($i = 0; $i -lt $Bytes.Length; $i += 4) {
        $sum += Read-BootLong $Bytes $i
        if ($sum -gt 4294967295) { $sum -= 4294967295 }
    }
    return $sum
}

function Test-BootSignature([byte[]]$Bytes, [int]$Offset, [byte[]]$Expected) {
    if ($Offset -lt 0 -or $Offset + $Expected.Length -gt $Bytes.Length) { return $false }
    for ($i = 0; $i -lt $Expected.Length; $i++) {
        if ($Bytes[$Offset+$i] -ne $Expected[$i]) { return $false }
    }
    return $true
}

function Set-KickstartBootText([byte[]]$Bank, [string]$Text) {
    if ($Bank.Length -ne 524288 -or (Get-BootSum $Bank) -ne 4294967295) {
        throw 'BootText requires a valid, checksummed 512 KiB F8 bank.'
    }
    if ($Text -notmatch '\A[ -~]{1,30}\z' -or [string]::IsNullOrWhiteSpace($Text)) {
        throw 'BootText must contain 1 to 30 printable ASCII characters.'
    }
    $base = 0xF80000
    $footer = 0x7FFE8
    $strapTags = @()
    $lastResidentEnd = 0
    # Look for self-referencing ROMTags rather than fixed absolute file offsets.
    for ($i = 0; $i -lt $footer - 26; $i += 2) {
        if ($Bank[$i] -ne 0x4A -or $Bank[$i+1] -ne 0xFC) { continue }
        if ((Read-BootLong $Bank ($i+2)) -ne ($base+$i)) { continue }
        $end = [int64](Read-BootLong $Bank ($i+6)) - $base
        if ($end -le $i -or $end -gt $footer) {
            throw ('BootText found an invalid resident EndSkip at 0x{0:X}.' -f $i)
        }
        if ($end -gt $lastResidentEnd) { $lastResidentEnd = $end }
        $name = [int64](Read-BootLong $Bank ($i+14)) - $base
        if ($name -ge 0 -and (Test-BootSignature $Bank $name ([byte[]](115,116,114,97,112,0)))) {
            $strapTags += [pscustomobject]@{ Start = $i; End = [int]$end }
        }
    }
    if ($strapTags.Count -ne 1) { throw 'BootText requires one recognisable strap resident in the boot bank.' }
    $strap = $strapTags[0]
    $hookSig = Convert-BootHex '47ED0042224B2C554EAEFFC4'
    $hooks = @()
    for ($i = $strap.Start; $i -le $strap.End - $hookSig.Length; $i += 2) {
        if ($Bank[$i] -eq $hookSig[0] -and (Test-BootSignature $Bank $i $hookSig)) { $hooks += $i }
    }
    if ($hooks.Count -ne 1) { throw 'BootText: unsupported strap text renderer; no ROM was patched.' }
    $hook = $hooks[0]

    # The tested 47.96 renderer uses two 560x145, four-plane bitmaps.
    # Allocate and display 18 extra rows but leave the original viewport
    # origin and original text coordinates untouched. Constants are checked
    # at their relative positions before any bytes are changed.
    $edits = @(
        @{ Offset = -580; Before = '203C000292F4'; After = '203C0002BA54' }, # allocation
        @{ Offset = 1190; Before = '203C000292F4'; After = '203C0002BA54' }, # free
        @{ Offset = -438; Before = '243C00000091'; After = '243C000000A3' }, # height
        @{ Offset = -420; Before = '47EB27A6'; After = '47EB2C92' }, # plane stride
        @{ Offset = -324; Before = 'D3FC0000A2DC'; After = 'D3FC0000B68C' }, # scratch
        @{ Offset = -318; Before = '203C000027A6'; After = '203C00002C92' }, # scratch size
        @{ Offset = -266; Before = '3B7C00910022'; After = '3B7C00A30022' }, # viewport
        @{ Offset = 1506; Before = '00000000000000000230009100C000FF'; After = '0000000000000000023000A300C000FF' }, # bitmap copy
        @{ Offset = -482; Before = '203C00280091' }, # unmodified viewport offset
        @{ Offset = -56; Before = '72704EAEFF10' }, # original version line
        @{ Offset = 1470; Before = 'FDFF00000070FE010000' } # original credit origin
    )
    foreach ($edit in $edits) {
        $at = $hook + $edit.Offset
        $sig = Convert-BootHex $edit.Before
        if ($at -lt $strap.Start -or $at + $sig.Length -gt $strap.End -or
            -not (Test-BootSignature $Bank $at $sig)) {
            throw ('BootText: unsupported strap geometry at relative offset {0}; no ROM was patched.' -f $edit.Offset)
        }
    }

    # Use only the final run of FF padding before the checksum/size/vectors,
    # and never overwrite a resident module.
    $pad = $footer
    while ($pad -gt 0 -and $Bank[$pad-1] -eq 0xFF) { $pad-- }
    if ($pad % 2) { $pad++ }
    if ($pad -lt $lastResidentEnd) {
        throw 'BootText: unused tail overlaps a resident; refusing to patch.'
    }

    # Reuse the original Text call then add one independent Move/Text call.
    # 240-pixel credit block, 8-pixel characters, baseline 157 (blank row).
    $x = [int]((240 - 8 * $Text.Length) / 2)
    $body = '48E7C0C0224B203C{0:X8}223C0000009D4EAEFF1041FA0010224B{1:X4}4EAEFFC44CDF03034E75' -f $x, (0x7000 + $Text.Length)
    # Convert-BootHex returns a single byte-array object, not a stream of
    # bytes. Wrapping that function invocation in @() nests the array.
    # Copy the flat buffers directly, avoiding PowerShell array coercion.
    [byte[]]$originalCall = $Bank[$hook..($hook+11)]
    [byte[]]$bodyBytes = Convert-BootHex $body
    [byte[]]$textBytes = [Text.Encoding]::ASCII.GetBytes($Text)
    $payloadSize = $originalCall.Length + $bodyBytes.Length + $textBytes.Length
    if ($payloadSize % 2) { $payloadSize++ }
    [byte[]]$payload = New-Object byte[] $payloadSize
    [Array]::Copy($originalCall, 0, $payload, 0, $originalCall.Length)
    [Array]::Copy($bodyBytes, 0, $payload, $originalCall.Length, $bodyBytes.Length)
    [Array]::Copy($textBytes, 0, $payload, ($originalCall.Length + $bodyBytes.Length), $textBytes.Length)
    if ($pad + $payload.Length -gt $footer) {
        throw "BootText needs $($payload.Length) bytes of free F8 ROM space."
    }

    [byte[]]$result = $Bank.Clone()
    foreach ($edit in $edits) {
        if ($edit.ContainsKey('After')) {
            [byte[]]$new = Convert-BootHex $edit.After
            [Array]::Copy($new, 0, $result, ($hook+$edit.Offset), $new.Length)
        }
    }
    [Array]::Copy($payload, 0, $result, $pad, $payload.Length)
    [byte[]]$jump = Convert-BootHex ('4EB9{0:X8}4E714E714E71' -f ($base+$pad))
    [Array]::Copy($jump, 0, $result, $hook, $jump.Length)
    [Array]::Clear($result, $footer, 4)
    [byte[]]$check = Convert-BootHex ('{0:X8}' -f ([uint64]4294967295 - (Get-BootSum $result)))
    [Array]::Copy($check, 0, $result, $footer, 4)
    if ((Get-BootSum $result) -ne 4294967295) { throw 'BootText checksum validation failed.' }
    Write-Host ('BootText applied: "{0}" ({1} bytes at F8+0x{2:X})' -f $Text, $payload.Length, $pad)
    return ,$result
}
