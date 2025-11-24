# FuturePrime

A cross-chain AMM pool providing liquidity for synthetic Bitcoin perpetual futures and related derivatives on Stacks.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)
- [License](#license)

## Overview

FuturePrime is a decentralized finance (DeFi) protocol built on the Stacks blockchain that enables users to trade synthetic Bitcoin perpetual futures with up to 100x leverage. The protocol combines an Automated Market Maker (AMM) for token swaps with a perpetual futures trading system, all powered by liquidity providers who earn fees from trading activity.

## Features

### Core Functionality

- **AMM Liquidity Pool**: Constant product AMM (x*y=k) for swapping between STX and synthetic BTC
- **Perpetual Futures Trading**: Open long/short positions with customizable leverage up to 100x
- **LP Token System**: Fungible tokens representing liquidity provider shares
- **Synthetic BTC**: Fungible token representing synthetic Bitcoin exposure

### Trading Features

- **Leveraged Positions**: Support for 1x to 100x leverage on perpetual positions
- **Position Management**: Open, close, and add collateral to positions
- **Liquidation Mechanism**: Automatic liquidation for undercollateralized positions with 10% liquidator rewards
- **Slippage Protection**: Minimum output parameters for swap operations

### Protocol Features

- **Cross-Chain Bridge Support**: Registry for cross-chain bridge integrations
- **Oracle Price Feeds**: External price oracle for accurate BTC pricing
- **Funding Rate System**: Periodic funding payments between long and short positions
- **Emergency Pause**: Contract owner can pause all operations if needed

## Technical Specifications

### Protocol Parameters

| Parameter | Value | Description |
|-----------|-------|-------------|
| Max Leverage | 100x | Maximum allowed leverage for perpetual positions |
| Liquidation Threshold | 80% | Position value threshold for liquidation eligibility |
| Protocol Fee | 0.3% | Fee charged on swaps (30/10000) |
| Funding Rate Interval | 144 blocks | Approximately 1 day between funding rate updates |
| Precision | 6 decimals | Numerical precision for calculations |
| Initial Oracle Price | $50,000 | Default BTC price (with 6 decimal precision) |

### Token Definitions

- **lp-token**: Fungible token representing LP shares
- **synth-btc**: Fungible token representing synthetic Bitcoin

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | err-owner-only | Operation restricted to contract owner |
| u101 | err-insufficient-balance | Insufficient token balance |
| u102 | err-invalid-amount | Invalid amount specified |
| u103 | err-pool-empty | Pool has no liquidity |
| u104 | err-slippage-exceeded | Output below minimum specified |
| u105 | err-position-not-found | Position ID does not exist |
| u106 | err-insufficient-collateral | Not enough collateral |
| u107 | err-invalid-leverage | Leverage outside valid range |
| u108 | err-position-liquidatable | Position can be liquidated |
| u109 | err-not-liquidatable | Position not eligible for liquidation |
| u110 | err-paused | Protocol is paused |
| u111 | err-zero-amount | Zero amount not allowed |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) - Clarity development environment
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) - For deployment

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-username/FuturePrime.git
cd FuturePrime
```

2. Navigate to the contract directory:
```bash
cd FuturePrime_contract
```

3. Install dependencies and check the contract:
```bash
clarinet check
```

4. Run tests:
```bash
clarinet test
```

5. Start a local development console:
```bash
clarinet console
```

## Usage Examples

### Adding Liquidity

Provide STX to the liquidity pool and receive LP tokens:

```clarity
;; Add 1000 STX to the pool
(contract-call? .FuturePrime add-liquidity u1000000000)
```

### Removing Liquidity

Withdraw your liquidity by burning LP tokens:

```clarity
;; Remove liquidity by burning 500 LP tokens
(contract-call? .FuturePrime remove-liquidity u500000000)
```

### Swapping Tokens

Swap STX for synthetic BTC:

```clarity
;; Swap 100 STX for synth-btc, minimum 0.001 synth-btc output
(contract-call? .FuturePrime swap-stx-for-synth u100000000 u1000)
```

Swap synthetic BTC for STX:

```clarity
;; Swap 0.01 synth-btc for STX, minimum 50 STX output
(contract-call? .FuturePrime swap-synth-for-stx u10000 u50000000)
```

### Opening a Perpetual Position

Open a long position with leverage:

```clarity
;; Open a 10x long position with 100 STX collateral
(contract-call? .FuturePrime open-position true u100000000 u10)
```

Open a short position:

```clarity
;; Open a 5x short position with 200 STX collateral
(contract-call? .FuturePrime open-position false u200000000 u5)
```

### Managing Positions

Add collateral to an existing position:

```clarity
;; Add 50 STX collateral to position ID 0
(contract-call? .FuturePrime add-collateral u0 u50000000)
```

Close a position:

```clarity
;; Close position ID 0 and receive remaining value
(contract-call? .FuturePrime close-position u0)
```

### Liquidating Positions

Liquidate an undercollateralized position:

```clarity
;; Liquidate position ID 5 and receive 10% reward
(contract-call? .FuturePrime liquidate-position u5)
```

### Reading Contract State

Get pool information:

```clarity
(contract-call? .FuturePrime get-pool-info)
```

Get position details:

```clarity
(contract-call? .FuturePrime get-position u0)
```

Get swap quote:

```clarity
;; Get quote for swapping 100 STX to synth-btc
(contract-call? .FuturePrime get-swap-quote u100000000 true)
```

Check if position is liquidatable:

```clarity
(contract-call? .FuturePrime check-liquidatable u0)
```

## Contract Functions

### Public Functions

#### Liquidity Management

| Function | Parameters | Description |
|----------|------------|-------------|
| `add-liquidity` | `stx-amount: uint` | Add STX liquidity to the pool and receive LP tokens |
| `remove-liquidity` | `lp-amount: uint` | Burn LP tokens to withdraw STX and synth-btc |

#### Swap Functions

| Function | Parameters | Description |
|----------|------------|-------------|
| `swap-stx-for-synth` | `stx-amount: uint, min-synth-out: uint` | Swap STX for synthetic BTC |
| `swap-synth-for-stx` | `synth-amount: uint, min-stx-out: uint` | Swap synthetic BTC for STX |

#### Position Management

| Function | Parameters | Description |
|----------|------------|-------------|
| `open-position` | `is-long: bool, collateral: uint, leverage: uint` | Open a new perpetual position |
| `close-position` | `position-id: uint` | Close a position and receive remaining value |
| `add-collateral` | `position-id: uint, amount: uint` | Add collateral to an existing position |
| `liquidate-position` | `position-id: uint` | Liquidate an undercollateralized position |

#### Owner Functions

| Function | Parameters | Description |
|----------|------------|-------------|
| `update-oracle-price` | `new-price: uint` | Update the BTC oracle price |
| `update-funding-rate` | `new-rate: int` | Update the funding rate |
| `set-paused` | `paused: bool` | Pause or unpause the protocol |
| `register-bridge` | `bridge-address: principal, bridge-chain-id: uint` | Register a cross-chain bridge |

### Read-Only Functions

| Function | Parameters | Returns |
|----------|------------|---------|
| `get-pool-info` | None | Pool state including balances, prices, open interest |
| `get-position` | `position-id: uint` | Position details or none |
| `get-lp-info` | `user: principal` | LP token balance and deposited STX |
| `get-user-positions` | `user: principal` | List of user's position IDs |
| `get-swap-quote` | `input-amount: uint, is-stx-to-synth: bool` | Expected output for swap |
| `get-oracle-price` | None | Current oracle BTC price |
| `check-liquidatable` | `position-id: uint` | Whether position can be liquidated |
| `get-bridge-info` | `bridge-address: principal` | Bridge registration details |

## Deployment Guide

### Testnet Deployment

1. Configure your Stacks wallet with testnet STX

2. Update deployment settings in `Clarinet.toml` if needed

3. Deploy to testnet:
```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Ensure you have sufficient STX for deployment fees

2. Generate mainnet deployment plan:
```bash
clarinet deployments generate --mainnet
```

3. Review the deployment plan carefully

4. Apply the deployment:
```bash
clarinet deployments apply --mainnet
```

### Post-Deployment Setup

1. Initialize the oracle price with current BTC price:
```clarity
(contract-call? .FuturePrime update-oracle-price u50000000000)
```

2. Add initial liquidity to bootstrap the pool:
```clarity
(contract-call? .FuturePrime add-liquidity u10000000000)
```

3. Register any cross-chain bridges:
```clarity
(contract-call? .FuturePrime register-bridge 'SP... u1)
```

## Security Notes

### Important Considerations

1. **Oracle Dependency**: The protocol relies on accurate oracle price feeds. Ensure the oracle is properly maintained and secured to prevent price manipulation attacks.

2. **Owner Privileges**: The contract owner has significant control including:
   - Pausing all protocol operations
   - Updating oracle prices
   - Modifying funding rates
   - Registering bridges

   Consider implementing a multi-sig or timelock for owner operations in production.

3. **Liquidation Risks**: Positions can be liquidated when they fall below the 80% maintenance margin. Users should monitor their positions and maintain adequate collateral.

4. **Smart Contract Risk**: This contract has not been audited. Users should understand the risks of interacting with unaudited smart contracts.

5. **Leverage Risk**: High leverage amplifies both gains and losses. Users can lose their entire collateral if positions move against them.

6. **Liquidity Provider Risk**: LPs are exposed to impermanent loss and may also face losses if the pool cannot cover trader profits.

### Best Practices

- Start with small amounts to understand the protocol mechanics
- Always set appropriate slippage tolerance for swaps
- Monitor positions regularly when using leverage
- Maintain collateral well above liquidation thresholds
- Review all transaction parameters before signing

### Known Limitations

- Maximum of 50 positions per user
- Single oracle price source (centralization risk)
- No partial position closing (must close entire position)
- Funding payments not automatically processed

## Project Structure

```
FuturePrime/
├── README.md
└── FuturePrime_contract/
    ├── Clarinet.toml
    ├── contracts/
    │   └── FuturePrime.clar
    └── .cache/
```

## License

This project is open source. Please review the license file for terms of use.

## Contributing

Contributions are welcome. Please submit issues and pull requests to the project repository.

## Disclaimer

This software is provided "as is" without warranty of any kind. Use at your own risk. Always conduct thorough research and consider seeking professional advice before interacting with DeFi protocols.
