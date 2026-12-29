# PowerShell Battleship Game
# Features: CPU AI Player
# TODO: Add "Sonar" feature to reveal a 3x3 area once per game
# TODO: Implement AI difficulty levels
# TODO: Add AI vs. AI spectator mode
# TODO: Add LAN multiplayer support
# TODO: Dynamically adjust Monte Carlo simulation parameters to ensure the AI always shoots within 3 seconds of starting its turn

# Debug mode - pass this parameter to see ship locations
param(
  [switch]$Debug,
  [switch]$ShipTypeOnHit,
  [switch]$HidePlayerShips,
  [switch]$ShowCPUShips,
  [switch]$ShotLog,
  # Keep this the first non-switch parameter, so "-ShotLog game.log" binds the path to it.
  [string]$ShotLogPath,
  [ValidateRange(0,1000000)]
  [int]$CpuTestRounds = 0,
  [ValidateRange(100,100000)]
  [int]$CpuTestSamples = 1000
)

# Game Configuration
$BOARD_SIZE = 10
$SHIPS = @(
    @{Name="Aircraft Carrier"; Size=5},
    @{Name="Battleship"; Size=4},
    @{Name="Cruiser"; Size=3},
    @{Name="Submarine"; Size=3},
    @{Name="Destroyer"; Size=2}
)

# Game State
$PlayerBoard = @{}
$CPUBoard = @{}
$PlayerShips = @{}
$CPUShips = @{}
$GameStats = @{
    PlayerHits = 0
    PlayerMisses = 0
    CPUHits = 0
    CPUMisses = 0
    PlayerShipsSunk = 0
    CPUShipsSunk = 0
    Turns = 0
}

$SelfPlayMode = $CpuTestRounds -gt 0
$ShotHistory = [System.Collections.Generic.List[string]]::new()

# Colors for display
$Colors = @{
    Miss = "Cyan"
    Text = "White"
    Border = "Gray"
}

# Board cells use exact RGB values, so the terminal's color theme cannot remap them.
$AnsiColors = @{
    Reset = "$([char]27)[0m"
    Board = "$([char]27)[48;2;0;70;160m"     # dark blue background
    Hit = "$([char]27)[38;2;255;70;70m"      # red
    Miss = "$([char]27)[38;2;135;206;250m"   # light blue
    Ship = "$([char]27)[38;2;255;220;0m"     # yellow
    Sunk = "$([char]27)[38;2;255;70;70m"     # red
    Grid = "$([char]27)[38;2;255;255;255m"   # white
}

function Clear-BattleshipConsole {
    try {
        Clear-Host -ErrorAction Stop
    } catch {
        # Piped and noninteractive hosts do not provide a screen buffer.
    }
}

function Initialize-BattleshipBoard {
    # Initialize empty boards
    for ($row = 0; $row -lt $BOARD_SIZE; $row += 1) {
        for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
            $coord = "$([char](65+$row))$($col+1)"
            $PlayerBoard[$coord] = @{State="Water"; Ship= $null}
            $CPUBoard[$coord] = @{State="Water"; Ship= $null}
        }
    }
    
    # Place ships for both players - use script scope variables
    Add-BattleshipFleet -Board $PlayerBoard -ShipHash $PlayerShips
    Add-BattleshipFleet -Board $CPUBoard -ShipHash $CPUShips
}

function Add-BattleshipFleet {
    param($Board, $ShipHash, [switch]$NoAdjacentShips)

    if ($NoAdjacentShips) {
        $random = New-Object System.Random

        function Add-BattleshipSpacedShip {
            param($Board, $ShipHash, [int]$ShipIndex, $Random)

            if ($ShipIndex -ge $SHIPS.Count) {
                return $true
            }

            $ship = $SHIPS[$ShipIndex]
            $placements = @()

            for ($row = 0; $row -lt $BOARD_SIZE; $row += 1) {
                for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
                    if ($col + $ship.Size -le $BOARD_SIZE) {
                        $coordinates = @()
                        for ($i = 0; $i -lt $ship.Size; $i += 1) {
                            $coordinates += "$([char](65+$row))$($col+$i+1)"
                        }
                        $placements += ,@{Coordinates=$coordinates}
                    }
                    if ($row + $ship.Size -le $BOARD_SIZE) {
                        $coordinates = @()
                        for ($i = 0; $i -lt $ship.Size; $i += 1) {
                            $coordinates += "$([char](65+$row+$i))$($col+1)"
                        }
                        $placements += ,@{Coordinates=$coordinates}
                    }
                }
            }

            for ($i = $placements.Count - 1; $i -gt 0; $i -= 1) {
                $j = $Random.Next(0, $i + 1)
                $temporary = $placements[$i]
                $placements[$i] = $placements[$j]
                $placements[$j] = $temporary
            }

            foreach ($placement in $placements) {
                $valid = $true
                foreach ($coord in $placement.Coordinates) {
                    if ($Board[$coord].State -ne "Water") {
                        $valid = $false
                        break
                    }

                    $row = [int][char]$coord[0] - 65
                    $col = [int]$coord.Substring(1) - 1
                    for ($rowOffset = -1; $rowOffset -le 1; $rowOffset += 1) {
                        for ($colOffset = -1; $colOffset -le 1; $colOffset += 1) {
                            if ($rowOffset -eq 0 -and $colOffset -eq 0) {
                                continue
                            }
                            $neighborRow = $row + $rowOffset
                            $neighborCol = $col + $colOffset
                            if ($neighborRow -ge 0 -and $neighborRow -lt $BOARD_SIZE -and
                                $neighborCol -ge 0 -and $neighborCol -lt $BOARD_SIZE) {
                                $neighborCoord = "$([char](65+$neighborRow))$($neighborCol+1)"
                                if ($Board[$neighborCoord].State -ne "Water") {
                                    $valid = $false
                                    break
                                }
                            }
                        }
                        if (-not $valid) {
                            break
                        }
                    }
                    if (-not $valid) {
                        break
                    }
                }

                if (-not $valid) {
                    continue
                }

                foreach ($coord in $placement.Coordinates) {
                    $Board[$coord] = @{State="Ship"; Ship=$ship.Name}
                }
                $ShipHash[$ship.Name] = @{
                    Size=$ship.Size
                    Hits=0
                    Sunk=$false
                    Coordinates=@($placement.Coordinates)
                }

                if (Add-BattleshipSpacedShip -Board $Board -ShipHash $ShipHash -ShipIndex ($ShipIndex + 1) -Random $Random) {
                    return $true
                }

                foreach ($coord in $placement.Coordinates) {
                    $Board[$coord] = @{State="Water"; Ship=$null}
                }
                $ShipHash.Remove($ship.Name)
            }

            return $false
        }

        if (-not (Add-BattleshipSpacedShip -Board $Board -ShipHash $ShipHash -ShipIndex 0 -Random $random)) {
            throw "Unable to create a no-touch smart ship placement."
        }
        return
    }

    $random = New-Object System.Random
    
    foreach ($ship in $SHIPS) {
        $placed = $false
        while (-not $placed) {
            $orientation = $random.Next(0, 2)  # 0 = horizontal, 1 = vertical
            $startRow = $random.Next(0, $BOARD_SIZE)
            $startCol = $random.Next(0, $BOARD_SIZE)
            
            if ($orientation -eq 0) {  # Horizontal
                if ($startCol + $ship.Size -le $BOARD_SIZE) {
                    $valid = $true
                    for ($i = 0; $i -lt $ship.Size; $i += 1) {
                        $coord = "$([char](65+$startRow))$($startCol+$i+1)"
                        if ($Board[$coord].State -ne "Water") {
                            $valid = $false
                            break
                        }
                    }
                    if ($valid) {
                        $shipCoords = @()
                        for ($i = 0; $i -lt $ship.Size; $i += 1) {
                            $coord = "$([char](65+$startRow))$($startCol+$i+1)"
                            $Board[$coord] = @{State="Ship"; Ship=$ship.Name}
                            $shipCoords += $coord
                        }
                        $ShipHash[$ship.Name] = @{Size=$ship.Size; Hits=0; Sunk=$false; Coordinates=$shipCoords}
                        $placed = $true
                    }
                }
            } else {  # Vertical
                if ($startRow + $ship.Size -le $BOARD_SIZE) {
                    $valid = $true
                    for ($i = 0; $i -lt $ship.Size; $i += 1) {
                        $coord = "$([char](65+$startRow+$i))$($startCol+1)"
                        if ($Board[$coord].State -ne "Water") {
                            $valid = $false
                            break
                        }
                    }
                    if ($valid) {
                        $shipCoords = @()
                        for ($i = 0; $i -lt $ship.Size; $i += 1) {
                            $coord = "$([char](65+$startRow+$i))$($startCol+1)"
                            $Board[$coord] = @{State="Ship"; Ship=$ship.Name}
                            $shipCoords += $coord
                        }
                        $ShipHash[$ship.Name] = @{Size=$ship.Size; Hits=0; Sunk=$false; Coordinates=$shipCoords}
                        $placed = $true
                    }
                }
            }
        }
    }
}

function Reset-BattleshipPlayerBoard {
    for ($row = 0; $row -lt $BOARD_SIZE; $row += 1) {
        for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
            $coord = "$([char](65+$row))$($col+1)"
            $PlayerBoard[$coord] = @{State="Water"; Ship=$null}
        }
    }
    $PlayerShips.Clear()
}

function Reset-BattleshipCpuBoard {
    for ($row = 0; $row -lt $BOARD_SIZE; $row += 1) {
        for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
            $coord = "$([char](65+$row))$($col+1)"
            $CPUBoard[$coord] = @{State="Water"; Ship=$null}
        }
    }
    $CPUShips.Clear()
}

function Read-BattleshipPlayerFleet {
    Reset-BattleshipPlayerBoard

    foreach ($ship in $SHIPS) {
        $placed = $false
        while (-not $placed) {
            Clear-BattleshipConsole
            Write-Host "Place your $($ship.Name) ($($ship.Size) cells)" -ForegroundColor $Colors.Text
            Show-BattleshipBoard -Board $PlayerBoard -Title "Your Board" -ForceShowShips

            $coordinateInput = Read-Host "Enter starting coordinate (for example, A1)"
            $orientationInput = Read-Host "Enter orientation (H for horizontal, V for vertical)"
            if ($null -eq $coordinateInput -or $null -eq $orientationInput) {
                Write-Host "Placement input ended before the ship was placed." -ForegroundColor $Colors.Miss
                return $false
            }
            $coordinate = $coordinateInput.ToString().Trim().ToUpper()
            $orientation = $orientationInput.ToString().Trim().ToUpper()

            if ($coordinate -notmatch "^([A-J])(10|[1-9])$") {
                Write-Host "Invalid coordinate. Use a cell from A1 to J10." -ForegroundColor $Colors.Miss
                [void](Read-Host "Press Enter to try again")
                continue
            }
            if ($orientation -ne "H" -and $orientation -ne "V") {
                Write-Host "Invalid orientation. Enter H or V." -ForegroundColor $Colors.Miss
                [void](Read-Host "Press Enter to try again")
                continue
            }

            $row = [int][char]$coordinate[0] - 65
            $col = [int]$coordinate.Substring(1) - 1
            $shipCoords = @()
            $valid = $true

            if ($orientation -eq "H") {
                if ($col + $ship.Size -gt $BOARD_SIZE) {
                    $valid = $false
                } else {
                    for ($i = 0; $i -lt $ship.Size; $i += 1) {
                        $coord = "$([char](65+$row))$($col+$i+1)"
                        if ($PlayerBoard[$coord].State -ne "Water") {
                            $valid = $false
                            break
                        }
                    }
                }
            } else {
                if ($row + $ship.Size -gt $BOARD_SIZE) {
                    $valid = $false
                } else {
                    for ($i = 0; $i -lt $ship.Size; $i += 1) {
                        $coord = "$([char](65+$row+$i))$($col+1)"
                        if ($PlayerBoard[$coord].State -ne "Water") {
                            $valid = $false
                            break
                        }
                    }
                }
            }

            if (-not $valid) {
                Write-Host "That ship would not fit or overlaps another ship." -ForegroundColor $Colors.Miss
                [void](Read-Host "Press Enter to try again")
                continue
            }

            if ($orientation -eq "H") {
                for ($i = 0; $i -lt $ship.Size; $i += 1) {
                    $coord = "$([char](65+$row))$($col+$i+1)"
                    $PlayerBoard[$coord] = @{State="Ship"; Ship=$ship.Name}
                    $shipCoords += $coord
                }
            } else {
                for ($i = 0; $i -lt $ship.Size; $i += 1) {
                    $coord = "$([char](65+$row+$i))$($col+1)"
                    $PlayerBoard[$coord] = @{State="Ship"; Ship=$ship.Name}
                    $shipCoords += $coord
                }
            }
            $PlayerShips[$ship.Name] = @{Size=$ship.Size; Hits=0; Sunk=$false; Coordinates=$shipCoords}
            $placed = $true
        }
    }
    return $true
}

function Show-BattleshipAnimation {
    param($Message, $Delay = 500)

    if ($SelfPlayMode) { return }
    
    Write-Host "`n" -NoNewline
    foreach ($char in $Message.ToCharArray()) {
        Write-Host $char -NoNewline -ForegroundColor $Colors.Text
        Start-Sleep -Milliseconds 50
    }
    Write-Host "`n"
    Start-Sleep -Milliseconds $Delay
}

function Show-BattleshipBoard {
    param($Board, $Title, [switch]$ForceShowShips, [switch]$ShowPlayerShips)
    
    Write-Host "`n$Title`n" -ForegroundColor $Colors.Text
    Write-Host (Get-BattleshipColumnHeader) -ForegroundColor $Colors.Border

    for ($row = 0; $row -le $BOARD_SIZE; $row += 1) {
        Write-BattleshipGridLine -Line $row
        Write-Host ""
        if ($row -lt $BOARD_SIZE) {
            Write-BattleshipBoardRow -Board $Board -Title $Title -Row $row -ForceShowShips:$ForceShowShips -ShowPlayerShips:$ShowPlayerShips
            Write-Host ""
        }
    }
    Write-Host ""
}

function Get-BattleshipColumnHeader {
    # Four columns per cell, to line up with the grid.
    "    " + (-join (1..$BOARD_SIZE | ForEach-Object { " {0,-3}" -f $_ }))
}

function Write-BattleshipGridLine {
    # Line 0 is the top edge, $BOARD_SIZE the bottom edge, and anything between is a separator.
    param([int]$Line)

    # Box-drawing characters are written as code points: Windows PowerShell would misread them in this UTF-8 file.
    $left, $middle, $right = if ($Line -eq 0) { 0x250C, 0x252C, 0x2510 }
        elseif ($Line -eq $BOARD_SIZE) { 0x2514, 0x2534, 0x2518 }
        else { 0x251C, 0x253C, 0x2524 }
    $segment = [string][char]0x2500 * 3
    $border = "$([char]$left)$((@($segment) * $BOARD_SIZE) -join [char]$middle)$([char]$right)"

    Write-Host "   " -NoNewline
    [Console]::Out.Write("$($AnsiColors.Board)$($AnsiColors.Grid)$border$($AnsiColors.Reset)")
}

function Write-BattleshipBoardRow {
    param($Board, $Title, [int]$Row, [switch]$ForceShowShips, [switch]$ShowPlayerShips, [switch]$ShowCPUShipsOnBoard)

    Write-Host " $([char](65+$Row)) " -NoNewline -ForegroundColor $Colors.Border
    $wall = "$($AnsiColors.Board)$($AnsiColors.Grid)$([char]0x2502)"
    for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
        $coord = "$([char](65+$Row))$($col+1)"
        $cell = $Board[$coord]

        switch ($cell.State) {
            "Water" { $ansiColor = ""; $symbol = " " }
            "Hit" { $ansiColor = $AnsiColors.Hit; $symbol = "X" }
            "Miss" { $ansiColor = $AnsiColors.Miss; $symbol = "O" }
            "Ship" {
                $showShips = $false
                if ($Title -eq "Your Board" -and ($ForceShowShips -or $ShowPlayerShips -or -not $HidePlayerShips -or $Debug)) {
                    $showShips = $true
                }
                if ($Title -eq "CPU Board" -and ($ShowCPUShips -or $ShowCPUShipsOnBoard -or $Debug)) {
                    $showShips = $true
                }

                if ($showShips) {
                    $ansiColor = $AnsiColors.Ship
                    $symbol = $cell.Ship.Substring(0,1).ToUpper()
                } else {
                    $ansiColor = ""
                    $symbol = " "
                }
            }
            "Sunk" {
                $ansiColor = $AnsiColors.Sunk
                $symbol = $cell.Ship.Substring(0,1).ToUpper()
            }
        }

        [Console]::Out.Write("$wall$($AnsiColors.Board)$ansiColor $symbol $($AnsiColors.Reset)")
    }
    [Console]::Out.Write("$wall$($AnsiColors.Reset)")
}

function Show-BattleshipBoardPair {
    param(
        [switch]$ForceShowPlayerShips,
        [switch]$ShowCPUShipsOnBoard
    )

    Write-Host ""
    Write-Host ("{0,-48}{1}" -f "Your Board","CPU Board") -ForegroundColor $Colors.Text
    Write-Host "$(Get-BattleshipColumnHeader)    $(Get-BattleshipColumnHeader)" -ForegroundColor $Colors.Border

    for ($row = 0; $row -le $BOARD_SIZE; $row += 1) {
        Write-BattleshipGridLine -Line $row
        Write-Host "    " -NoNewline
        Write-BattleshipGridLine -Line $row
        Write-Host ""
        if ($row -lt $BOARD_SIZE) {
            Write-BattleshipBoardRow -Board $PlayerBoard -Title "Your Board" -Row $row -ForceShowShips:$ForceShowPlayerShips
            Write-Host "    " -NoNewline
            Write-BattleshipBoardRow -Board $CPUBoard -Title "CPU Board" -Row $row -ShowCPUShipsOnBoard:$ShowCPUShipsOnBoard
            Write-Host ""
        }
    }
    Write-Host ""
}

function Show-BattleshipGameStatistic {
    Write-Host "=== GAME STATISTICS ===" -ForegroundColor $Colors.Text
    Write-Host "Turns: $($GameStats.Turns)" -ForegroundColor $Colors.Text
    Write-Host "Player: $($GameStats.PlayerHits) hits, $($GameStats.PlayerMisses) misses" -ForegroundColor $Colors.Text
    Write-Host "CPU:    $($GameStats.CPUHits) hits, $($GameStats.CPUMisses) misses" -ForegroundColor $Colors.Text
    Write-Host "Ships Sunk - Player: $($GameStats.PlayerShipsSunk)/5, CPU: $($GameStats.CPUShipsSunk)/5" -ForegroundColor $Colors.Text
    Write-Host "=======================" -ForegroundColor $Colors.Text
}

function Get-BattleshipPlayerMove {
    while ($true) {
        $moveInput = Read-Host "Enter your target (e.g., A1): "
        if ($null -eq $moveInput) {
            return $null
        }
        $move = $moveInput.ToString().Trim().ToUpper()
        
        if ($move -match "^([A-J])(10|[1-9])$") {
            if ($CPUBoard[$move].State -eq "Water" -or $CPUBoard[$move].State -eq "Ship") {
                return $move
            } else {
                Write-Host "You already targeted that coordinate!" -ForegroundColor $Colors.Miss
            }
        } else {
            Write-Host "Invalid coordinate! Use format like A1, B5, J10" -ForegroundColor $Colors.Miss
        }
    }
}

function Get-BattleshipShipPlacement {
    param([int]$Size)

    $placements = @()
    # Generate every in-bounds horizontal placement for this ship size.
    for ($row = 0; $row -lt $BOARD_SIZE; $row += 1) {
        for ($col = 0; $col -le $BOARD_SIZE - $Size; $col += 1) {
            $placement = @()
            for ($i = 0; $i -lt $Size; $i += 1) {
                $placement += "$([char](65+$row))$($col+$i+1)"
            }
            $placements += ,$placement
        }
    }
    # Generate every in-bounds vertical placement for this ship size.
    for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
        for ($row = 0; $row -le $BOARD_SIZE - $Size; $row += 1) {
            $placement = @()
            for ($i = 0; $i -lt $Size; $i += 1) {
                $placement += "$([char](65+$row+$i))$($col+1)"
            }
            $placements += ,$placement
        }
    }
    return $placements
}

function Get-BattleshipProbabilityDensityMap {
    param($Board, $Ships, [int]$Samples = $CpuTestSamples)

    $random = New-Object System.Random
    $misses = @{}
    $sunk = @{}
    $hits = @{}

    $sunkCount = 0
    foreach ($shipName in $Ships.Keys) {
        if ($Ships[$shipName].Sunk) {
            $sunkCount += 1
        }
    }
    # Additive ramp: each sunk ship raises the previous effective total by 2,500 samples.
    $effectiveSamples = [int]$Samples
    for ($ramp = 0; $ramp -lt $sunkCount; $ramp += 1) {
        $effectiveSamples += 2500
    }

    for ($row = 0; $row -lt $BOARD_SIZE; $row += 1) {
        for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
            $coord = "$([char](65+$row))$($col+1)"
            switch ($Board[$coord].State) {
                "Miss" { [void]($misses[$coord] = $true) }
                "Sunk" { [void]($sunk[$coord] = $true) }
                "Hit" { [void]($hits[$coord] = $true) }
            }
        }
    }

    $remainingSizes = @()
    foreach ($shipName in $Ships.Keys) {
        $ship = $Ships[$shipName]
        # A sunk ship is removed from the fleet model along with all of its cells.
        if (-not $ship.Sunk -and $ship.Hits -lt $ship.Size) {
            $remainingSizes += $ship.Size
        }
    }
    if ($remainingSizes.Count -eq 0) {
        return @{}
    }

    $sizeCounts = @{}
    foreach ($size in $remainingSizes) {
        [void]($sizeCounts[$size] = [int]$sizeCounts[$size] + 1)
    }

    $candidatePlacements = @{}
    foreach ($size in $sizeCounts.Keys) {
        $validPlacements = @()
        foreach ($placement in @(Get-BattleshipShipPlacement -Size $size)) {
            $valid = $true
            foreach ($coord in $placement) {
                # Misses and sunk ships cannot contain another remaining ship.
                if ($misses.ContainsKey($coord) -or $sunk.ContainsKey($coord)) {
                    $valid = $false
                    break
                }
            }
            if ($valid) {
                $validPlacements += ,$placement
            }
        }
        [void]($candidatePlacements[$size] = $validPlacements)
    }

    $counts = @{}
    $drawn = 0

    $sizesDescending = @($sizeCounts.Keys | Sort-Object -Descending)
        for ($sample = 0; $sample -lt $effectiveSamples; $sample += 1) {
            $occupied = @{}
            $remainingHits = @{}
            foreach ($coord in $hits.Keys) {
                [void]($remainingHits[$coord] = $true)
            }
            $validSample = $true

            foreach ($size in $sizesDescending) {
                for ($shipIndex = 0; $shipIndex -lt [int]$sizeCounts[$size]; $shipIndex += 1) {
                    $placementList = @($candidatePlacements[$size])
                    if ($placementList.Count -eq 0) {
                        $validSample = $false
                        break
                    }

                    $chosen = $null
                    for ($attempt = 0; $attempt -lt 16; $attempt += 1) {
                        $placement = $null
                        if ($remainingHits.Count -gt 0 -and $random.NextDouble() -lt 0.75) {
                            $hitKeys = @($remainingHits.Keys)
                            $hitCoord = $hitKeys[$random.Next(0, $hitKeys.Count)]
                            $hitPlacements = @()
                            foreach ($candidate in $placementList) {
                                if ($candidate -contains $hitCoord) {
                                    $hitPlacements += ,$candidate
                                }
                            }
                            if ($hitPlacements.Count -gt 0) {
                                $placement = $hitPlacements[$random.Next(0, $hitPlacements.Count)]
                            }
                        }

                        if ($null -eq $placement) {
                            $placement = $placementList[$random.Next(0, $placementList.Count)]
                        }

                        $conflict = $false
                        foreach ($coord in $placement) {
                            if ($occupied.ContainsKey($coord)) {
                                $conflict = $true
                                break
                            }
                        }
                        if (-not $conflict) {
                            $chosen = $placement
                            break
                        }
                    }

                    if ($null -eq $chosen) {
                        $validSample = $false
                        break
                    }

                    foreach ($coord in $chosen) {
                        [void]($occupied[$coord] = $true)
                        $remainingHits.Remove($coord)
                    }
                }
                if (-not $validSample) { break }
            }

            if ($validSample -and $remainingHits.Count -eq 0) {
                $drawn += 1
                foreach ($coord in $occupied.Keys) {
                    [void]($counts[$coord] = [int]$counts[$coord] + 1)
                }
            }
        }

    if ($drawn -eq 0) {
        return @{}
    }

    $density = @{}
    foreach ($coord in $counts.Keys) {
        [void]($density[$coord] = [double]$counts[$coord] / [double]$drawn)
    }
    return $density
}

function Get-BattleshipCpuMove {
    param($Board, $Ships)

    $random = New-Object System.Random
    $density = Get-BattleshipProbabilityDensityMap -Board $Board -Ships $Ships

    $remainingSizes = @()
    foreach ($shipName in $Ships.Keys) {
        $ship = $Ships[$shipName]
        if (-not $ship.Sunk -and $ship.Hits -lt $ship.Size) {
            $remainingSizes += $ship.Size
        }
    }
    $smallestRemaining = if ($remainingSizes.Count -gt 0) { ($remainingSizes | Measure-Object -Minimum).Minimum } else { 1 }

    $bestCoord = $null
    $bestDensity = -1.0
    $bestParity = $false
    for ($row = 0; $row -lt $BOARD_SIZE; $row += 1) {
        for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
            $coord = "$([char](65+$row))$($col+1)"
            if ($Board[$coord].State -ne "Water" -and $Board[$coord].State -ne "Ship") {
                continue
            }

            $cellDensity = [double]$density[$coord]
            # Checking only r+c modulo the smallest ship skips redundant cells in the hunt phase.
            $parity = (($row + $col) % [int]$smallestRemaining) -eq 0
            if ($cellDensity -gt $bestDensity -or
                ($cellDensity -eq $bestDensity -and $parity -and -not $bestParity)) {
                $bestCoord = $coord
                $bestDensity = $cellDensity
                $bestParity = $parity
            }
        }
    }
    if ($null -ne $bestCoord) {
        return $bestCoord
    }

    # Fallback hunt: prefer adjacent cells around an unsunk hit.
    $recentHits = $Board.GetEnumerator() | Where-Object { $_.Value.State -eq "Hit" }
    if ($recentHits) {
        foreach ($hit in $recentHits) {
            $coord = $hit.Key
            $row = [int][char]$coord[0] - 65
            $col = [int]$coord.Substring(1) - 1
            foreach ($dir in @(@(0,1), @(0,-1), @(1,0), @(-1,0))) {
                $newRow = $row + $dir[0]
                $newCol = $col + $dir[1]
                if ($newRow -ge 0 -and $newRow -lt $BOARD_SIZE -and $newCol -ge 0 -and $newCol -lt $BOARD_SIZE) {
                    $newCoord = "$([char](65+$newRow))$($newCol+1)"
                    if ($Board[$newCoord].State -eq "Water" -or $Board[$newCoord].State -eq "Ship") {
                        return $newCoord
                    }
                }
            }
        }
    }

    $available = @()
    for ($row = 0; $row -lt $BOARD_SIZE; $row += 1) {
        for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
            $coord = "$([char](65+$row))$($col+1)"
            if ($Board[$coord].State -eq "Water" -or $Board[$coord].State -eq "Ship") {
                $available += $coord
            }
        }
    }
    if ($available.Count -gt 0) {
        return $available[$random.Next(0, $available.Count)]
    }
    return $null
}

function Get-BattleshipCheapCpuMove {
    param($Board)

    $recentHits = $Board.GetEnumerator() | Where-Object { $_.Value.State -eq "Hit" }
    if ($recentHits) {
        foreach ($hit in $recentHits) {
            $coord = $hit.Key
            $row = [int][char]$coord[0] - 65
            $col = [int]$coord.Substring(1) - 1
            foreach ($dir in @(@(0,1), @(0,-1), @(1,0), @(-1,0))) {
                $newRow = $row + $dir[0]
                $newCol = $col + $dir[1]
                if ($newRow -ge 0 -and $newRow -lt $BOARD_SIZE -and $newCol -ge 0 -and $newCol -lt $BOARD_SIZE) {
                    $candidate = "$([char](65+$newRow))$($newCol+1)"
                    if ($Board[$candidate].State -eq "Water" -or $Board[$candidate].State -eq "Ship") {
                        return $candidate
                    }
                }
            }
        }
    }

    $available = @()
    for ($row = 0; $row -lt $BOARD_SIZE; $row += 1) {
        for ($col = 0; $col -lt $BOARD_SIZE; $col += 1) {
            $coord = "$([char](65+$row))$($col+1)"
            if ($Board[$coord].State -eq "Water" -or $Board[$coord].State -eq "Ship") {
                $available += $coord
            }
        }
    }
    if ($available.Count -gt 0) {
        $random = New-Object System.Random
        return $available[$random.Next(0, $available.Count)]
    }
    return $null
}

function Stop-BattleshipCpuMove {
    if ($null -ne $script:CPUPrecomputation) {
        if ($null -ne $script:CPUPrecomputation.PowerShell) {
            try { $script:CPUPrecomputation.PowerShell.Stop() } catch {}
            $script:CPUPrecomputation.PowerShell.Dispose()
        }
        if ($null -ne $script:CPUPrecomputation.Runspace) {
            $script:CPUPrecomputation.Runspace.Close()
            $script:CPUPrecomputation.Runspace.Dispose()
        }
        $script:CPUPrecomputation = $null
    }
}

function Start-BattleshipCpuMove {
    param($Board, $Ships)

    Stop-BattleshipCpuMove

    $initialSessionState = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    foreach ($functionName in @("Get-BattleshipShipPlacement", "Get-BattleshipProbabilityDensityMap", "Get-BattleshipCpuMove")) {
        $functionInfo = Get-Item "Function:$functionName"
        $entry = [System.Management.Automation.Runspaces.SessionStateFunctionEntry]::new($functionName, $functionInfo.ScriptBlock)
        $initialSessionState.Commands.Add($entry)
    }
    [void]$initialSessionState.Variables.Add(
        [System.Management.Automation.Runspaces.SessionStateVariableEntry]::new("BOARD_SIZE", $BOARD_SIZE, $null)
    )
    [void]$initialSessionState.Variables.Add(
        [System.Management.Automation.Runspaces.SessionStateVariableEntry]::new("CpuTestSamples", $CpuTestSamples, $null)
    )

    $runspace = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($initialSessionState)
    $runspace.Open()
    $powerShell = [System.Management.Automation.PowerShell]::Create()
    $powerShell.Runspace = $runspace
    # The live board is safe to share: it only changes on the CPU's shot, after this work has ended.
    [void]$powerShell.AddCommand("Get-BattleshipCpuMove").AddParameter("Board", $Board).AddParameter("Ships", $Ships)

    $script:CPUPrecomputation = @{
        PowerShell = $powerShell
        Handle = $powerShell.BeginInvoke()
        Runspace = $runspace
    }
}

function Receive-BattleshipCpuMove {
    param($Board, [int]$TimeoutMilliseconds = 3000)

    $move = $null
    if ($script:CPUPrecomputation.Handle.AsyncWaitHandle.WaitOne($TimeoutMilliseconds)) {
        $move = [string]($script:CPUPrecomputation.PowerShell.EndInvoke($script:CPUPrecomputation.Handle) | Select-Object -Last 1)
    }
    # Cancels the smart AI if it is still running, so a late answer can never replace the simple AI's shot.
    Stop-BattleshipCpuMove

    $script:CpuMoveSource = "smart"
    if (-not $move) {
        $move = Get-BattleshipCheapCpuMove -Board $Board
        $script:CpuMoveSource = "simple"
    }
    return $move
}

function Add-BattleshipShotLogEntry {
    param($IsPlayerMove, $Coord, $Was, $Result)

    if ($SelfPlayMode) { return }

    $shooter = if ($IsPlayerMove) { "Player" } else { "CPU ($script:CpuMoveSource)" }
    $ShotHistory.Add(("{0,-6}{1,-14}{2,-6}{3,-7}{4}" -f $GameStats.Turns, $shooter, $Coord, $Was, $Result))
}

function Write-BattleshipShotLog {
    param([string]$Path)

    # No shots means nothing to report, and no reason to overwrite an earlier log.
    if ($ShotHistory.Count -eq 0) { return }

    $lines = @("=== SHOT LOG ===")
    foreach ($ship in $SHIPS) {
        $lines += "$($ship.Name): Player $($PlayerShips[$ship.Name].Coordinates -join ' ') | CPU $($CPUShips[$ship.Name].Coordinates -join ' ')"
    }
    $lines += "{0,-6}{1,-14}{2,-6}{3,-7}{4}" -f "Turn", "Shooter", "Cell", "Was", "Result"
    $lines += $ShotHistory
    $lines += "Ships lost - Player: $($GameStats.PlayerShipsSunk)/5, CPU: $($GameStats.CPUShipsSunk)/5"

    if ($Path) {
        try {
            Set-Content -LiteralPath $Path -Value $lines -ErrorAction Stop
            "Shot log written to $Path" | Out-Host
            return
        } catch {
            Write-Warning "Could not write the shot log to '$Path', so it is shown here instead. $_"
        }
    }
    $lines | Out-Host
}

function Invoke-BattleshipMove {
    param($Board, $Coord, $Ships, $IsPlayerMove)

    if ($null -eq $Coord -or -not $Board.ContainsKey($Coord)) {
        return $false
    }
    $cell = $Board[$Coord]
    $was = $cell.State
    if ($was -ne "Ship" -and $was -ne "Water") {
        Add-BattleshipShotLogEntry $IsPlayerMove $Coord $was "Ignored"
        return $false
    }

    if ($cell.State -eq "Ship") {
        # Hit!
        $Board[$Coord].State = "Hit"
        $shipName = $cell.Ship
        $Ships[$shipName].Hits += 1

        # Check if ship is sunk
        $isSunk = $Ships[$shipName].Hits -eq $Ships[$shipName].Size
        if ($isSunk) {
            # All coordinates of this exact ship become excluded sunk cells, and unsunk-hit targeting drops it immediately.
            foreach ($shipCoord in $Ships[$shipName].Coordinates) {
                $Board[$shipCoord].State = "Sunk"
            }
            $Ships[$shipName].Sunk = $true
            if ($IsPlayerMove) { $GameStats.CPUShipsSunk += 1 } else { $GameStats.PlayerShipsSunk += 1 }
        }

        $result = "Hit $shipName $($Ships[$shipName].Hits)/$($Ships[$shipName].Size)"
        if ($isSunk) { $result += " SUNK" }
        Add-BattleshipShotLogEntry $IsPlayerMove $Coord $was $result

        if ($IsPlayerMove) {
            $GameStats.PlayerHits += 1
            Show-BattleshipTurn
            if ($ShipTypeOnHit) {
                Show-BattleshipAnimation "HIT! You hit the CPU's $shipName!" 300
            } else {
                Show-BattleshipAnimation "HIT!" 300
            }
        } else {
            $GameStats.CPUHits += 1
            if ($ShipTypeOnHit) {
                Show-BattleshipAnimation "CPU HIT! Your $shipName was hit!" 300
            } else {
                Show-BattleshipAnimation "CPU HIT!" 300
            }
        }
        
        if ($isSunk) {
            if ($IsPlayerMove) {
                Show-BattleshipAnimation "SUNK! You sank the CPU's $shipName!" 500
            } else {
                Show-BattleshipAnimation "SUNK! CPU sank your $shipName!" 500
            }
        }
        
        return $true
    } else {
        # Miss
        $Board[$Coord].State = "Miss"
        Add-BattleshipShotLogEntry $IsPlayerMove $Coord $was "Miss"

        if ($IsPlayerMove) {
            $GameStats.PlayerMisses += 1
            Show-BattleshipTurn
            Show-BattleshipAnimation "MISS!" 200
        } else {
            $GameStats.CPUMisses += 1
            Show-BattleshipAnimation "CPU MISS!" 200
        }
        
        return $false
    }
}

function Test-BattleshipGameOver {
    if ($GameStats.CPUShipsSunk -eq 5) {
        Show-BattleshipAnimation "VICTORY! You sank all CPU ships!" 1000
        return $true
    }
    if ($GameStats.PlayerShipsSunk -eq 5) {
        Show-BattleshipAnimation "DEFEAT! CPU sank all your ships!" 1000
        return $true
    }
    return $false
}

function Start-BattleshipCpuSelfPlay {
    param([int]$Rounds)

    $cpuOneWins = 0
    $cpuTwoWins = 0
    $totalTurns = 0
    $totalMoves = 0
    $progressEvery = [Math]::Max(1, [Math]::Floor($Rounds / 10))

    for ($round = 1; $round -le $Rounds; $round += 1) {
        Initialize-BattleshipBoard
        foreach ($key in @($GameStats.Keys)) {
            $GameStats[$key] = 0
        }

        $roundTurns = 0
        while ($true) {
            $roundTurns += 1

            $cpuOneMove = Get-BattleshipCpuMove -Board $CPUBoard -Ships $CPUShips
            if ($null -eq $cpuOneMove) { break }
            [void](Invoke-BattleshipMove -Board $CPUBoard -Coord $cpuOneMove -Ships $CPUShips -IsPlayerMove $true)
            $totalMoves += 1
            if ($GameStats.CPUShipsSunk -eq 5) {
                $cpuOneWins += 1
                break
            }

            $cpuTwoMove = Get-BattleshipCpuMove -Board $PlayerBoard -Ships $PlayerShips
            if ($null -eq $cpuTwoMove) { break }
            [void](Invoke-BattleshipMove -Board $PlayerBoard -Coord $cpuTwoMove -Ships $PlayerShips -IsPlayerMove $false)
            $totalMoves += 1
            if ($GameStats.PlayerShipsSunk -eq 5) {
                $cpuTwoWins += 1
                break
            }
        }

        $totalTurns += $roundTurns
        if ($Rounds -le 20 -or $round % $progressEvery -eq 0) {
            Write-Host "Completed round $round/$Rounds"
        }
    }

    Write-Host ""
    Write-Host "CPU self-play results ($Rounds rounds)"
    Write-Host "CPU One wins: $cpuOneWins"
    Write-Host "CPU Two wins: $cpuTwoWins"
    Write-Host "Average turns per round: $([Math]::Round($totalTurns / [double]$Rounds, 2))"
    Write-Host "Average shots: $([Math]::Round($totalMoves / [double]$Rounds, 2))"
}

function Show-BattleshipWelcome {
    Clear-BattleshipConsole
    Write-Host "    =================" -ForegroundColor $Colors.Text
    Write-Host "        BATTLESHIP   " -ForegroundColor $Colors.Text
    Write-Host "    =================" -ForegroundColor $Colors.Text
    Write-Host ""
    Show-BattleshipAnimation "Preparing for naval combat..." 600
    Show-BattleshipAnimation "Enemy detected..." 400
    Show-BattleshipAnimation "Deploying ships..." 600
    Start-Sleep -Milliseconds 500
}

function Show-BattleshipGameEnd {
    Clear-BattleshipConsole
    Write-Host ""
    Write-Host "    GAME OVER" -ForegroundColor $Colors.Text
    Write-Host "    =========" -ForegroundColor $Colors.Text
    Write-Host ""
    
    Show-BattleshipGameStatistic
    
    if ($GameStats.CPUShipsSunk -eq 5) {
        Write-Host ""
        Show-BattleshipAnimation "Congratulations, Admiral! You are victorious!" 1000
    } else {
        Write-Host ""
        Show-BattleshipAnimation "Better luck next time, Captain!" 1000
    }
    
    Write-Host ""
    Write-Host "Final Boards:" -ForegroundColor $Colors.Text
    Show-BattleshipBoardPair -ForceShowPlayerShips -ShowCPUShipsOnBoard
}

function Show-BattleshipDebugInfo {
    if (-not $Debug) { return }
    
    Write-Host "=== DEBUG MODE ===" -ForegroundColor "Magenta"
    Write-Host "Player Ships:" -ForegroundColor "Magenta"
    foreach ($shipName in $PlayerShips.Keys) {
        Write-Host "  $shipName`: $($PlayerShips[$shipName].Coordinates -join ', ')" -ForegroundColor "Magenta"
    }
    Write-Host "CPU Ships:" -ForegroundColor "Magenta"
    foreach ($shipName in $CPUShips.Keys) {
        Write-Host "  $shipName`: $($CPUShips[$shipName].Coordinates -join ', ')" -ForegroundColor "Magenta"
    }
    Write-Host "=================" -ForegroundColor "Magenta"
}

function Show-BattleshipTurn {
    if ($SelfPlayMode) { return }

    Clear-BattleshipConsole
    Write-Host "Turn $($GameStats.Turns)" -ForegroundColor $Colors.Text
    Show-BattleshipGameStatistic
    Show-BattleshipBoardPair
    Show-BattleshipDebugInfo
}

# Main Game Loop
function Start-BattleshipGame {
    Show-BattleshipWelcome
    Initialize-BattleshipBoard

    while ($true) {
        $placementChoiceInput = Read-Host "Place your ships manually, randomly, or smart-randomly? (M/R/S)"
        if ($null -eq $placementChoiceInput) {
            break
        }
        $placementChoice = $placementChoiceInput.ToString().Trim().ToUpper()
        if ($placementChoice -eq "" -or $placementChoice -eq "R") {
            break
        }
        if ($placementChoice -eq "M") {
            $manualPlacementComplete = Read-BattleshipPlayerFleet
            if (-not $manualPlacementComplete) {
                return
            }
            break
        }
        if ($placementChoice -eq "S") {
            Reset-BattleshipPlayerBoard
            Add-BattleshipFleet -Board $PlayerBoard -ShipHash $PlayerShips -NoAdjacentShips
            Reset-BattleshipCpuBoard
            Add-BattleshipFleet -Board $CPUBoard -ShipHash $CPUShips -NoAdjacentShips
            break
        }
        Write-Host "Enter M for manual placement, R for random placement, or S for smart-random placement." -ForegroundColor $Colors.Miss
    }

    $script:CPUPrecomputation = $null
    while ($true) {
        $GameStats.Turns += 1
        Show-BattleshipTurn

        # The smart AI starts on the CPU's next shot while the player aims.
        Start-BattleshipCpuMove -Board $PlayerBoard -Ships $PlayerShips

        # Player's turn
        $playerMove = Get-BattleshipPlayerMove
        if ($null -eq $playerMove) {
            break
        }
        [void](Invoke-BattleshipMove -Board $CPUBoard -Coord $playerMove -Ships $CPUShips -IsPlayerMove $true)

        if (Test-BattleshipGameOver) { break }
        
        # CPU's turn
        $cpuMove = Receive-BattleshipCpuMove -Board $PlayerBoard
        Show-BattleshipAnimation "CPU targeting $cpuMove..." 300
        [void](Invoke-BattleshipMove -Board $PlayerBoard -Coord $cpuMove -Ships $PlayerShips -IsPlayerMove $false)
        
        if (Test-BattleshipGameOver) { break }
        
        Start-Sleep -Milliseconds 800
    }
    
    Stop-BattleshipCpuMove
    Show-BattleshipGameEnd
}

# Start the game
if ($SelfPlayMode) {
    Start-BattleshipCpuSelfPlay -Rounds $CpuTestRounds
} else {
    try {
        Start-BattleshipGame
    } finally {
        # Also runs on Ctrl+C or an error, so an unfinished game still leaves a log.
        if ($ShotLog -or $ShotLogPath) { Write-BattleshipShotLog -Path $ShotLogPath }
    }
}