# Experimental E0 guard for Neptune 6.5 ROM startup (plain coldstart resident).
# No upstream code, Kickstart images or proprietary modules are included.
# Run only on a freshly built, checksummed E0 bank with the nine pinned USB modules.
function Read-UsbLong([byte[]]$Bank, [int]$Offset) {
    return ([uint64]$Bank[$Offset] * 16777216 +
        [uint64]$Bank[$Offset+1] * 65536 +
        [uint64]$Bank[$Offset+2] * 256 + [uint64]$Bank[$Offset+3])
}

function Write-UsbLong([byte[]]$Bank, [int]$Offset, [uint64]$Value) {
    for ($i = 0; $i -lt 4; $i++) {
        $Bank[$Offset+$i] = [byte](($Value -shr (24-8*$i)) -band 255)
    }
}

function Set-OptionalUsbStartup([byte[]]$Bank) {
    if ($Bank.Length -ne 524288 -or -not (Test-KickChecksum $Bank)) {
        throw 'OptionalUSB requires a valid 512 KiB E0 bank.'
    }
    $base = 0xE00000
    $footer = 0x7FFE8
    $stub = $footer - 80
    $nameBytes = [Text.Encoding]::ASCII.GetBytes("Neptune ROM Init" + [char]0)
    $tags = @()
    for ($i = 0; $i -le $footer-26; $i += 2) {
        if ($Bank[$i] -ne 0x4A -or $Bank[$i+1] -ne 0xFC) { continue }
        if ((Read-UsbLong $Bank ($i+2)) -ne ($base+$i)) { continue }
        $end = [int64](Read-UsbLong $Bank ($i+6)) - $base
        if ($end -le $i -or $end -gt $stub) {
            throw 'OptionalUSB: invalid EndSkip or a resident overlaps the reserved tail.'
        }
        $name = [int64](Read-UsbLong $Bank ($i+14)) - $base
        if ($name -lt 0 -or $name + $nameBytes.Length -gt $footer) { continue }
        $match = $true
        for ($j = 0; $j -lt $nameBytes.Length; $j++) {
            if ($Bank[$name+$j] -ne $nameBytes[$j]) { $match = $false; break }
        }
        if ($match) { $tags += [pscustomobject]@{ Offset = $i; End = $end } }
    }
    if ($tags.Count -ne 1) { throw 'OptionalUSB: expected exactly one Neptune ROM Init resident.' }
    $tag = $tags[0].Offset
    # Match Neptune 6.5's plain RTF_COLDSTART, version 6, NT_TASK, priority -46.
    # Never redirect an AUTOINIT table or arbitrary library init routine.
    if ($Bank[$tag+10] -ne 1 -or $Bank[$tag+11] -ne 6 -or
        $Bank[$tag+12] -ne 1 -or $Bank[$tag+13] -ne 210) {
        throw 'OptionalUSB: unexpected Neptune resident flags/version/type/priority.'
    }
    [uint64]$original = Read-UsbLong $Bank ($tag+22)
    if ($original -lt $base+16 -or $original -ge $base+$tags[0].End -or
        ($original -band 1) -ne 0) {
        throw 'OptionalUSB: original RT_INIT is not a valid E0 code address.'
    }
    for ($i = $stub; $i -lt $footer; $i++) {
        if ($Bank[$i] -ne 255) { throw 'OptionalUSB: tail is not unused FF padding.' }
    }

    # 68000-compatible wrapper, 46 code bytes plus 20-byte resource string.
    # Save d0/d1/a0/a1 (including original resident arguments); a6 = ExecBase.
    #   move.l d0,-(sp); move.l d1,-(sp); move.l a0,-(sp); move.l a1,-(sp)
    #   lea resource(pc),a1; jsr -498(a6)  ; Exec OpenResource
    #   tst.l d0; beq.s absent
    #   movea.l (sp)+,a1; movea.l (sp)+,a0; move.l (sp)+,d1; move.l (sp)+,d0
    #   jmp original_init
    # absent:
    #   movea.l (sp)+,a1; movea.l (sp)+,a0; move.l (sp)+,d1; move.l (sp)+,d0
    #   moveq #0,d0; rts
    # resource: dc.b "devicetree.resource",0
    $hex = '2F002F012F082F0943FA00244EAEFE0E4A80670E225F205F221F201F4EF9' +
           ('{0:X8}' -f $original) + '225F205F221F201F70004E75'
    [byte[]]$code = New-Object byte[] ($hex.Length / 2)
    for ($i = 0; $i -lt $code.Length; $i++) {
        $code[$i] = [Convert]::ToByte($hex.Substring(2*$i,2),16)
    }
    [byte[]]$resource = [Text.Encoding]::ASCII.GetBytes("devicetree.resource" + [char]0)
    if ($code.Length -ne 46 -or $resource.Length -ne 20) { throw 'OptionalUSB: internal stub length error.' }
    [byte[]]$result = $Bank.Clone()
    [Array]::Copy($code,0,$result,$stub,$code.Length)
    [Array]::Copy($resource,0,$result,($stub+$code.Length),$resource.Length)
    Write-UsbLong $result ($tag+22) ($base+$stub)

    # Refresh only the E0 checksum. Keep size and vectors unchanged.
    Write-UsbLong $result $footer 0
    [uint64]$sum = 0
    for ($i = 0; $i -lt $result.Length; $i += 4) {
        $sum += Read-UsbLong $result $i
        if ($sum -gt 4294967295) { $sum -= 4294967295 }
    }
    Write-UsbLong $result $footer (4294967295-$sum)
    if (-not (Test-KickChecksum $result)) { throw 'OptionalUSB: regenerated checksum failed.' }
    Write-Host ('OptionalUSB: Neptune RT_INIT 0x{0:X8} -> 0x{1:X8}; E0 checksum verified.' -f $original, ($base+$stub))
    return ,$result
}
