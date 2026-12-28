BeforeAll {
    $scriptPath = Join-Path $PSScriptRoot '../Deploy-Battleship.ps1'
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)
    foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
        Invoke-Expression $definition.Extent.Text
    }
}

Describe 'CPU move plan during human play' {
    BeforeEach {
        $script:PlayerBoard = @{
            A1 = @{ State = 'Water' }
            A2 = @{ State = 'Water' }
            A3 = @{ State = 'Sunk' }
            A4 = @{ State = 'Hit' }
        }
        $script:CPUBoard = @{ B1 = @{ State = 'Water' }; B2 = @{ State = 'Water' } }
        $script:PlayerShips = @{}
        $script:CPUShips = @{}
        $script:GameStats = @{
            Turns = 0; PlayerHits = 0; PlayerMisses = 0; CPUHits = 0; CPUMisses = 0
            PlayerShipsSunk = 0; CPUShipsSunk = 0
        }
        $script:Colors = @{ Text = 'White' }
        $script:receiveCount = 0
        $script:fallbackCount = 0
        $script:playerMoveCount = 0

        Mock Show-Welcome {}
        Mock Initialize-Boards {}
        Mock Read-Host { 'R' }
        Mock Start-Cpu-Move-Plan {}
        Mock Stop-Cpu-Move-Plan {}
        Mock Clear-Console {}
        Mock Display-GameStats {}
        Mock Display-Boards-Side-By-Side {}
        Mock Show-Debug-Info {}
        Mock Show-Animation {}
        Mock Show-Game-End {}
        Mock Start-Sleep {}
        Mock Get-Player-Move {
            $script:playerMoveCount += 1
            if ($script:playerMoveCount -gt 2) { return $null }
            "B$script:playerMoveCount"
        }
        Mock Get-Cheap-CPU-Move {
            $script:fallbackCount += 1
            "A$script:fallbackCount"
        }
        Mock Receive-Cpu-Move-Plan {
            $script:receiveCount += 1
            if ($script:receiveCount -eq 2) {
                $script:CPUMovePlan = $script:pendingPlan
            }
        }
        Mock Check-Game-Over { ($script:GameStats.CPUHits + $script:GameStats.CPUMisses) -ge 2 }
    }

    It 'skips stale plan entries after a fallback shot' {
        $script:pendingPlan = @('A1', 'A3', 'A4', 'Z1', $null, 'A2')

        Start-Game

        $script:PlayerBoard.A1.State | Should -Be 'Miss'
        $script:PlayerBoard.A2.State | Should -Be 'Miss'
        $script:fallbackCount | Should -Be 1
        $script:GameStats.Turns | Should -Be 2
    }

    It 'uses the fallback when the entire plan is stale' {
        $script:pendingPlan = @('A1', 'A3', 'A4')

        Start-Game

        $script:PlayerBoard.A2.State | Should -Be 'Miss'
        $script:fallbackCount | Should -Be 2
        $script:GameStats.Turns | Should -Be 2
    }

    It 'keeps an unfired ship square in the plan' {
        $script:PlayerBoard.A2 = @{ State = 'Ship'; Ship = 'Destroyer' }
        $script:PlayerShips.Destroyer = @{ Hits = 0; Size = 2; Sunk = $false; Coordinates = @('A2', 'B2') }
        $script:pendingPlan = @('A1', 'A2')

        Start-Game

        $script:PlayerBoard.A2.State | Should -Be 'Hit'
        $script:GameStats.CPUHits | Should -Be 1
        $script:fallbackCount | Should -Be 1
    }
}
