@{
    Run    = @{
        Path     = @('./tests')
        PassThru = $true
        Exit     = $false
    }
    Output = @{
        Verbosity = 'Detailed'
    }
    TestResult = @{
        Enabled      = $true
        OutputFormat = 'NUnitXml'
        OutputPath   = './TestResults.xml'
    }
}
