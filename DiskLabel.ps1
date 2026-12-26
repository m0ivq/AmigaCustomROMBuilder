# Experimental 3.2 strap floppy-label patch.
# Requires the binary/checksum utilities in BootText.ps1.
function Set-KickstartDiskLabel([byte[]]$Bank, [string]$Text) {
    if ($Bank.Length -ne 524288 -or (Get-BootSum $Bank) -ne 4294967295) {
        throw 'DiskLabel requires a valid, checksummed 512 KiB F8 bank.'
    }
    if ($Text -cnotmatch '\A[ -~]+\z' -or [string]::IsNullOrWhiteSpace($Text)) {
        throw 'DiskLabel must contain printable ASCII characters.'
    }
    # Greedy wrapping at spaces, never split a word or silently clip text.
    $lines = @()
    $line = ''
    foreach ($word in ($Text.Trim() -split ' +')) {
        if ($word.Length -gt 9) { throw 'DiskLabel words must not exceed 9 characters.' }
        if (-not $line) { $line = $word }
        elseif (($line.Length + 1 + $word.Length) -le 9) { $line += ' ' + $word }
        else { $lines += $line; $line = $word }
    }
    if ($line) { $lines += $line }
    if ($lines.Count -gt 2) { throw 'DiskLabel cannot fit: use at most two lines of 9 characters, wrapping at spaces.' }
    $base = 0xF80000
    $footer = 0x7FFE8
    $strapTags = @()
    $lastResidentEnd = 0
    for ($i = 0; $i -lt $footer - 26; $i += 2) {
        if ($Bank[$i] -ne 0x4A -or $Bank[$i+1] -ne 0xFC) { continue }
        if ((Read-BootLong $Bank ($i+2)) -ne ($base+$i)) { continue }
        $end = [int64](Read-BootLong $Bank ($i+6)) - $base
        if ($end -le $i -or $end -gt $footer) {
            throw ('DiskLabel found an invalid resident EndSkip at 0x{0:X}.' -f $i)
        }
        if ($end -gt $lastResidentEnd) { $lastResidentEnd = $end }
        $name = [int64](Read-BootLong $Bank ($i+14)) - $base
        if ($name -ge 0 -and (Test-BootSignature $Bank $name ([byte[]](115,116,114,97,112,0)))) {
            $strapTags += [pscustomobject]@{ Start = $i; End = [int]$end }
        }
    }
    if ($strapTags.Count -ne 1) { throw 'DiskLabel requires one recognisable strap resident.' }
    $strap = $strapTags[0]
    # Hook the first complete bitmap copy, after the original vector art
    # has been drawn, before the sixteen animation frame bitmaps are made.
    $hookSig = Convert-BootHex '4CBA00FF039C41ED00DC43ED0104'
    $hooks = @()
    for ($i = $strap.Start; $i -le $strap.End - $hookSig.Length; $i += 2) {
        if ($Bank[$i] -eq $hookSig[0] -and (Test-BootSignature $Bank $i $hookSig)) { $hooks += $i }
    }
    if ($hooks.Count -ne 1) { throw 'DiskLabel: unsupported strap animation renderer; no ROM was patched.' }
    $hook = $hooks[0]
    # Confirm the floppy geometry, frame-copy instructions, and original
    # clipping rectangles. This is not a general-purpose graphics patch.
    $checks = @(
        @{ Offset = -456; Hex = '51CBFFC2600001C2' },
        @{ Offset = 18; Hex = '7E0F45ED012C47FA03B048474CBA007F038E3E3CFFFF41ED00DC224A' },
        @{ Offset = 50; Hex = '4CBA003F0388D65B6F0A41ED00DC224A4EAEFFE2' },
        @{ Offset = 80; Hex = '3B7C019A03AE3B7C005003B0303C0086' },
        @{ Offset = 846; Hex = 'FE07101C131B741B771C773B103B101CFC00111DFE06' },
        @{ Offset = 928; Hex = '00000000000000000230009100C000FF' },
        @{ Offset = 944; Hex = '019000370000000000A0001400C0' }
    )
    foreach ($item in $checks) {
        $at = $hook + $item.Offset
        [byte[]]$sig = Convert-BootHex $item.Hex
        if ($at -lt $strap.Start -or $at + $sig.Length -gt $strap.End -or
            -not (Test-BootSignature $Bank $at $sig)) {
            throw ('DiskLabel: unsupported animation geometry at relative offset {0}; no ROM was patched.' -f $item.Offset)
        }
    }
    # Original MOVEM.W uses PC-relative addressing. Rewrite it as absolute
    # addressing to the same table when replaying it in the injected code.
    $table = $base + $hook + 928
    $pad = $footer
    while ($pad -gt 0 -and $Bank[$pad-1] -eq 0xFF) { $pad-- }
    if ($pad % 2) { $pad++ }
    if ($pad -lt $lastResidentEnd) { throw 'DiskLabel: unused tail overlaps a resident.' }

    # Max 9 characters per line based on the initial visual test.
    # Each line is independently centred. One baseline at 126; for two
    # lines use 121 and 130, preserving the original label geometry.
    # Pen 4 is dark blue; restore pen 7 before replaying MOVEM.
    $codeLength = 30 + 60 * $lines.Count
    $textAddress = $base + $pad + $codeLength
    $body = '43ED004270044EAEFEAA'
    for ($n = 0; $n -lt $lines.Count; $n++) {
        $line = $lines[$n]
        $y = if ($lines.Count -eq 1) { 126 } else { 121 + 9 * $n }
        # graphics.library/TextLength measures the current font in pixels.
        # Sign-extend its WORD result, halve the width, and subtract from
        # label centre x477. Reload the text pointer after Move.
        $body += '41F9{0:X8}43ED0042{1:X4}4EAEFFCA48C0E288223C000001DD92802001223C{2:X8}43ED00424EAEFF1041F9{0:X8}43ED0042{1:X4}4EAEFFC4' -f $textAddress, (0x7000 + $line.Length), $y
        $textAddress += $line.Length
    }
    $body += '43ED004270074EAEFEAA4CB900FF{0:X8}4E75' -f $table
    [byte[]]$code = Convert-BootHex $body
    if ($code.Length -ne $codeLength) { throw 'DiskLabel internal code length mismatch.' }
    [byte[]]$labelBytes = [Text.Encoding]::ASCII.GetBytes(($lines -join ''))
    $payloadSize = $code.Length + $labelBytes.Length
    if ($payloadSize % 2) { $payloadSize++ }
    [byte[]]$payload = New-Object byte[] $payloadSize
    [Array]::Copy($code, 0, $payload, 0, $code.Length)
    [Array]::Copy($labelBytes, 0, $payload, $code.Length, $labelBytes.Length)
    if ($pad + $payload.Length -gt $footer) {
        throw "DiskLabel needs $($payload.Length) bytes of free F8 ROM space."
    }
    [byte[]]$result = $Bank.Clone()
    [Array]::Copy($payload, 0, $result, $pad, $payload.Length)
    [byte[]]$jump = Convert-BootHex ('4EB9{0:X8}' -f ($base+$pad))
    [Array]::Copy($jump, 0, $result, $hook, $jump.Length)
    [Array]::Clear($result, $footer, 4)
    [byte[]]$check = Convert-BootHex ('{0:X8}' -f ([uint64]4294967295 - (Get-BootSum $result)))
    [Array]::Copy($check, 0, $result, $footer, 4)
    if ((Get-BootSum $result) -ne 4294967295) { throw 'DiskLabel checksum validation failed.' }
    Write-Host ('DiskLabel applied: "{0}" ({1} bytes at F8+0x{2:X})' -f ($lines -join ' / '), $payload.Length, $pad)
    return ,$result
}
