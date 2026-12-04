# Registers (or replaces) the Windows scheduled task that runs addon-update.ps1 every hour and at logon,
# hidden, as the current user, only while logged on (no password stored). Remove it with:
#   Unregister-ScheduledTask -TaskName 'WoW Forever BiS - addon update' -Confirm:$false
$name = 'WoW Forever BiS - addon update'
$script = Join-Path $PSScriptRoot 'addon-update.ps1'
# conhost --headless: no window flashes while you play
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`""
$hourly = New-ScheduledTaskTrigger -Once -At (Get-Date).Date.AddHours((Get-Date).Hour + 1) -RepetitionInterval (New-TimeSpan -Hours 1)
$logon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$logon.Delay = 'PT5M'
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 1) -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $name -Action $action -Trigger $hourly, $logon -Settings $settings -Principal $principal -Description 'Imports a new Forever Leveling BiS addon version into the WoW Forever BiS site and publishes it.' -Force | Out-Null
"Registered '$name'."
