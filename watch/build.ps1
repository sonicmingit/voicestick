param([Parameter(Mandatory)][string]$BuildTools, [Parameter(Mandatory)][string]$PlatformJar,
      [string]$Jdk=$env:JAVA_HOME)
$ErrorActionPreference='Stop'
function RunTool($exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE) { throw "$exe failed ($LASTEXITCODE)" }
}
$out=Join-Path $PSScriptRoot '../build/watch5'
$tmp=Join-Path $out ([guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force "$tmp/classes","$tmp/dex" | Out-Null
RunTool "$BuildTools/aapt2.exe" @('compile','--dir',"$PSScriptRoot/res",'-o',"$tmp/resources.zip")
RunTool "$BuildTools/aapt2.exe" @('link','-o',"$tmp/base.apk",'--manifest',"$PSScriptRoot/AndroidManifest.xml",'-I',$PlatformJar,"$tmp/resources.zip")
$sources=@(Get-ChildItem "$PSScriptRoot/src/*.java" | ForEach-Object FullName)
RunTool "$Jdk/bin/javac.exe" (@('-encoding','UTF-8','-source','8','-target','8','-classpath',$PlatformJar,'-d',"$tmp/classes") + $sources)
RunTool "$Jdk/bin/jar.exe" @('cf',"$tmp/classes.jar",'-C',"$tmp/classes",'.')
RunTool "$Jdk/bin/java.exe" @('-cp',"$BuildTools/lib/d8.jar",'com.android.tools.r8.D8','--min-api','28','--lib',$PlatformJar,'--output',"$tmp/dex","$tmp/classes.jar")
RunTool "$Jdk/bin/jar.exe" @('uf',"$tmp/base.apk",'-C',"$tmp/dex",'classes.dex')
RunTool "$BuildTools/zipalign.exe" @('-f','4',"$tmp/base.apk","$tmp/aligned.apk")
$apk="$out/VoiceRely-Watch-0.1.7.apk"
$backupRoot = $env:WATCH_SIGNING_ROOT
if (!$backupRoot) {
    $config = Join-Path $env:LOCALAPPDATA 'Sonic/watch/signing.local.json'
    $backupRoot = (Get-Content -LiteralPath $config -Raw | ConvertFrom-Json).backupRoot
}
$directory = Join-Path $backupRoot 'cn.sonic.voicestick.watch'
$record = Get-Content -LiteralPath (Join-Path $directory 'signing.json') -Raw | ConvertFrom-Json
if ($record.applicationId -cne 'cn.sonic.voicestick.watch' -or $record.alias -cne 'watch' -or $record.keystore -cne 'watch-debug-unified.jks') {
    throw '原签名备份清单不匹配。'
}
$key = Join-Path $directory $record.keystore
if ((Get-FileHash -LiteralPath $key -Algorithm SHA256).Hash -ne $record.keystoreSha256) {
    throw '原签名密钥摘要不匹配。'
}
if (!$env:WATCH_STORE_PASSWORD) { $env:WATCH_STORE_PASSWORD = [Environment]::GetEnvironmentVariable('WATCH_STORE_PASSWORD', 'User') }
if (!$env:WATCH_STORE_PASSWORD) { throw '请配置 WATCH_STORE_PASSWORD。' }
RunTool "$Jdk/bin/java.exe" @('-jar',"$BuildTools/lib/apksigner.jar",'sign','--ks',$key,'--ks-key-alias','watch','--ks-pass','env:WATCH_STORE_PASSWORD','--out',$apk,"$tmp/aligned.apk")
RunTool "$Jdk/bin/java.exe" @('-jar',"$BuildTools/lib/apksigner.jar",'verify',$apk)
RunTool "$BuildTools/zipalign.exe" @('-c','4',$apk)
Write-Output $apk

