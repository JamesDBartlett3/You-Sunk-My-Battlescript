# You Sunk My Battlescript

A classic Battleship game implementation available in both PowerShell and Python.

## About

This repository contains two versions of the traditional Battleship naval combat game where you compete against an AI opponent to sink all enemy ships before yours are destroyed.

## Game Versions

### PowerShell Version
**File:** `Deploy-Battleship.ps1`

A feature-rich PowerShell implementation with:
- Colorful console display
- AI opponent with targeting logic
- Game statistics tracking
- Multiple debug and display options

**Usage:**
```powershell
.\Deploy-Battleship.ps1
```

**Optional Parameters:**
- `-Debug` - Show ship locations
- `-ShipTypeOnHit` - Display ship type when hit
- `-HidePlayerShips` - Hide your ships from display
- `-ShowCPUShips` - Show CPU ships (debug mode)
- `-ShotLog` - Print every shot when a human-vs-CPU game ends. Add a file path (`-ShotLog game.log`) to write the log to that file instead, replacing its contents
- `-CpuTestRounds` - Run CPU-vs-CPU rounds without delays or interaction
- `-CpuTestSamples` - Set the baseline Monte Carlo fleet-placement sample count (default: 1000); each sunk ship raises the previous total by 2,500 samples

In human-vs-CPU play, the game asks whether to place the player's ships manually, randomly, or with smart-random placement before combat begins. Smart-random placement applies to both fleets and prevents ships from touching, including diagonally.

Example CPU tuning run:
```powershell
.\Deploy-Battleship.ps1 -CpuTestRounds 100 -CpuTestSamples 15000
```

During human-vs-CPU play, the CPU's smart AI works out its next shot in the background while you aim. If it has not answered within 3 seconds of your shot, it is cancelled and a simpler hunt/miss AI takes that turn's shot instead.

### Python Version
**File:** `battleship.py`

A Python implementation featuring:
- ANSI color-coded display
- Smart AI with hunt mode
- Manual, random, or smart-random ship placement
- Side-by-side board view

**Usage:**
```bash
python battleship.py
```

## Game Rules

- Place 5 ships on a 10x10 grid:
  - Aircraft Carrier (5 spaces)
  - Battleship (4 spaces)
  - Cruiser (3 spaces)
  - Submarine (3 spaces)
  - Destroyer (2 spaces)
- Take turns firing at opponent's grid coordinates
- First player to sink all enemy ships wins

## License

MIT License - See [LICENSE](LICENSE) file for details.
