$ErrorActionPreference='Stop'
Add-Type -Path "$env:USERPROFILE\.nuget\packages\mono.cecil\0.11.6\lib\netstandard2.0\Mono.Cecil.dll"
$targets=(Get-Content -Raw (Join-Path $PSScriptRoot 'static-5026-vs-5028.json') | ConvertFrom-Json).Method
function Read-Bodies([string]$file) {
    $assembly=[Mono.Cecil.AssemblyDefinition]::ReadAssembly($file)
    try {
        $table=@{}
        foreach ($signature in $targets) {
            $typeName=($signature.Split('::')[0] -split ' ')[-1]
            $type=$assembly.MainModule.GetType($typeName)
            if (!$type) {continue}
            $method=@($type.Methods | Where-Object FullName -eq $signature)
            if ($method.Count -ne 1) {continue}
            $body=$method[0].Body
            $parts=@(
                "init=$($body.InitLocals);max=$($body.MaxStackSize)"
                foreach ($variable in $body.Variables) {"local $($variable.VariableType.FullName)"}
                foreach ($il in $body.Instructions) {
                    if ($il.Operand -is [Mono.Cecil.Cil.Instruction[]]) {
                        "$($il.Offset) $($il.OpCode) " + (($il.Operand | ForEach-Object Offset) -join ',')
                    } else {$il.ToString()}
                }
                foreach ($h in $body.ExceptionHandlers) {
                    "handler $($h.HandlerType) $($h.CatchType) $($h.TryStart.Offset) $($h.TryEnd.Offset) $($h.HandlerStart.Offset) $($h.HandlerEnd.Offset) $($h.FilterStart.Offset)"
                }
            )
            $table[$signature]=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($parts -join [char]10))))
        }
        $table
    } finally {$assembly.Dispose()}
}
$old=Read-Bodies 'H:\Games\RimWorld1-7-4976-rev1043-Waylith\Assembly-CSharp.dll'
$new=Read-Bodies 'D:\Steam Library\steamapps\common\RimWorld\Assembly-CSharp.dll'
$rows=foreach ($s in $targets) {
    [pscustomobject]@{Method=$s;Rev1043=$old[$s];Rev893=$new[$s];Match=($old.ContainsKey($s) -and $new.ContainsKey($s) -and $old[$s] -eq $new[$s])}
}
$rows | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $PSScriptRoot 'static-4976-vs-5028.json')
"Exact decoded method body matches $(@($rows | Where-Object Match).Count)/$($rows.Count)"
