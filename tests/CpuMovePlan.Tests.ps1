BeforeAll {
    $scriptPath = Join-Path $PSScriptRoot '../Deploy-Battleship.ps1'
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)
    foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
        . ([scriptblock]::Create($definition.Extent.Text))
    }
}

Describe 'CPU shot during human play' {
    BeforeEach {
        $script:BOARD_SIZE = 10
        $script:CpuTestSamples = 100
        $script:SelfPlayMode = $false
        $script:ShotHistory = [System.Collections.Generic.List[string]]::new()
        $script:PlayerBoard = @{
            A1 = @{ State = 'Water' }
            A2 = @{ State = 'Ship'; Ship = 'Destroyer' }
        }
        $script:PlayerShips = @{ Destroyer = @{ Hits = 0; Size = 2; Sunk = $false; Coordinates = @('A2', 'A3') } }
        $script:GameStats = @{
            Turns = 1; PlayerHits = 0; PlayerMisses = 0; CPUHits = 0; CPUMisses = 0
            PlayerShipsSunk = 0; CPUShipsSunk = 0
        }

        Mock Get-BattleshipCheapCpuMove { 'A1' }
        Mock Show-BattleshipAnimation {}
    }

    It 'uses only the smart AI when it answers in time' {
        function Get-BattleshipCpuMove { 'A2' }

        Start-BattleshipCpuMove -Board $script:PlayerBoard -Ships $script:PlayerShips

        Receive-BattleshipCpuMove -Board $script:PlayerBoard | Should -Be 'A2'
        Should -Invoke Get-BattleshipCheapCpuMove -Times 0 -Exactly
    }

    It 'cancels a slow smart AI and uses the simple AI' {
        function Get-BattleshipCpuMove { Start-Sleep -Seconds 30; 'A2' }

        Start-BattleshipCpuMove -Board $script:PlayerBoard -Ships $script:PlayerShips
        $timer = [Diagnostics.Stopwatch]::StartNew()

        Receive-BattleshipCpuMove -Board $script:PlayerBoard -TimeoutMilliseconds 200 | Should -Be 'A1'
        $timer.Elapsed.TotalSeconds | Should -BeLessThan 10
        $script:CPUPrecomputation | Should -BeNullOrEmpty
    }

    It 'never overwrites a square that was already fired at' {
        $script:PlayerBoard.A2.State = 'Hit'

        Invoke-BattleshipMove -Board $script:PlayerBoard -Coord 'A2' -Ships $script:PlayerShips -IsPlayerMove $false | Should -BeFalse

        $script:PlayerBoard.A2.State | Should -Be 'Hit'
        $script:GameStats.CPUMisses | Should -Be 0
        $script:ShotHistory[0] | Should -Match 'Ignored'
    }
}
