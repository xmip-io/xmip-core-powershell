#
# The operator module's manifest. RootModule is the compiled assembly — this is
# a binary module, per ADR-0014: cmdlets and objects over the ABI, never a
# subprocess and never scraped JSON.
#
@{
    RootModule           = 'Xmip.PowerShell.psm1'
    RequiredAssemblies   = @('Xmip.PowerShell.dll')
    NestedModules        = @('Xmip.PowerShell.dll')
    FormatsToProcess     = @('Xmip.PowerShell.Format.ps1xml')
    ModuleVersion        = '0.3.0'
    GUID                 = '7c3d9f81-2e46-4b0a-9d15-8f6a1c24e7b3'
    Author               = 'Ilian Nilsson'
    CompanyName          = 'Xmip'
    Copyright            = 'Copyright (c) Ilian Nilsson. Licensed AGPL-3.0-or-later.'
    Description          = 'Operate Xmip from PowerShell, its live health in the prompt, over the operator surface.'

    PowerShellVersion    = '7.7.1'
    CompatiblePSEditions = @('Core')

    CmdletsToExport      = @(
        'Get-XmipAbi'
        'ConvertFrom-XmipStatus'
        'Get-XmipModuleDescriptor'
        'Get-XmipHealth'
        'Get-XmipScope'
        'Test-XmipNodeConfiguration'
        'Export-XmipIntegration'
        'Import-XmipIntegration'
        'Resolve-XmipEnvironment'
        'New-XmipCertificate'
        'Get-XmipCertificate'
        'Get-XmipDatabaseScript'
        'Suspend-XmipScope'
        'Resume-XmipScope'
        'Get-XmipAudit'
        'Get-XmipEventSubscription'
        'Get-XmipSubscription'
        'Get-XmipDeadMessage'
        'Get-XmipInstance'
        'Invoke-XmipAction'
        'Set-XmipSecret'
        'Get-XmipBreakpoint'
        'Set-XmipBreakpoint'
        'Remove-XmipBreakpoint'
        'Enable-XmipDebugger'
        'Disable-XmipDebugger'
        'Get-XmipReport'
    )
    FunctionsToExport    = @()
    VariablesToExport    = @()
    AliasesToExport      = @()

    # What a gallery shows of the module: the Xmip mark, from the estate's
    # one source of it (asset/brand/brand.toml).
    PrivateData          = @{
        PSData = @{
            IconUri = 'https://raw.githubusercontent.com/xmip-io/Xmip/main/asset/brand/icon/xmip-x-128.png'
        }
    }
}
