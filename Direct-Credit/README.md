# Decentralized Peer-to-Peer Lending Platform

A comprehensive Clarity smart contract that enables direct lending between users with collateral management, automated liquidations, reputation tracking, and platform fee collection on the Stacks blockchain.

## Overview

This smart contract provides a complete infrastructure for peer-to-peer lending without intermediaries. Borrowers can request loans with optional collateral, lenders can fund these loans, and the system automatically manages repayments, defaults, and liquidations while tracking participant reputation.

## Core Features

### Loan Management
- Create loan requests with customizable terms (amount, interest rate, duration)
- Optional collateral backing for loans
- Automated loan funding mechanism
- Structured repayment process
- Loan cancellation for unfunded requests

### Collateral System
- STX-based collateral deposits
- Automatic collateral lock during active loans
- Collateral return upon successful repayment
- Liquidation mechanism for defaulted loans
- Collateral tracking per loan and provider

### Reputation System
- Credit score tracking for all participants
- Performance metrics for borrowers and lenders
- Default count monitoring
- Total lending and borrowing volume tracking
- Dynamic credit score adjustments based on behavior

### Platform Economics
- Configurable platform fee (default 5%)
- Cumulative volume tracking
- Platform fee collection mechanism
- Emergency withdrawal functionality for contract owner

### Risk Management
- Maximum interest rate cap (100%)
- Loan duration constraints (1 to 52,560 blocks)
- Liquidation threshold monitoring
- Overdue loan detection
- Default flagging system

## Technical Specifications

### Constants

**Error Codes**
- `ERR-UNAUTHORIZED-ACCESS` (u100): Unauthorized transaction attempt
- `ERR-LOAN-RECORD-NOT-FOUND` (u101): Loan ID does not exist
- `ERR-LOAN-ALREADY-FUNDED` (u102): Loan has already been funded
- `ERR-LOAN-NOT-ACTIVE` (u103): Loan is not in active state
- `ERR-INSUFFICIENT-BALANCE` (u104): Insufficient balance for operation
- `ERR-LOAN-PAYMENT-OVERDUE` (u105): Loan payment is overdue
- `ERR-LOAN-NOT-OVERDUE` (u106): Loan has not reached maturity
- `ERR-LOAN-ALREADY-SETTLED` (u107): Loan has already been repaid
- `ERR-INVALID-LOAN-AMOUNT` (u108): Invalid loan amount specified
- `ERR-INVALID-LOAN-PERIOD` (u109): Invalid loan duration
- `ERR-INVALID-INTEREST-PERCENTAGE` (u110): Interest rate exceeds maximum
- `ERR-COLLATERAL-BELOW-MINIMUM` (u111): Insufficient collateral amount
- `ERR-LOAN-IN-DEFAULT` (u112): Loan is in default status

**Platform Parameters**
- Platform fee rate: 5% (500 basis points)
- Maximum interest rate: 100% (10,000 basis points)
- Minimum loan duration: 1 block
- Maximum loan duration: 52,560 blocks (approximately 1 year)
- Liquidation threshold: 120% (12,000 basis points)

**Loan Status Codes**
- Pending: u0 (awaiting funding)
- Funded: u1 (active loan)
- Repaid: u2 (successfully completed)
- Defaulted: u3 (marked as default)
- Liquidated: u4 (collateral seized)

### Data Structures

**Loan Registry**
Stores comprehensive loan information including:
- Borrower and lender addresses
- Principal amount and interest rate
- Loan duration and collateral details
- Block heights for key events (origination, funding, maturity, settlement)
- Current loan status
- Total repayment amount due

**Borrower-Lender Metrics**
Tracks participant statistics:
- Total amount borrowed and lent
- Number of loans received and provided
- Default count
- Credit score (0-200 scale, starting at 100)

**Secured Collateral Ledger**
Records collateral deposits:
- Locked amount per loan
- Asset contract reference (for future multi-asset support)

**Loan Transaction History**
Maintains transaction records:
- Transaction amount and block height
- Transaction category identifier

## Public Functions

### Borrower Functions

#### initiate-loan-request
Creates a new loan request with specified terms.

**Parameters:**
- `principal-amount` (uint): Loan amount requested
- `interest-percentage` (uint): Annual interest rate in basis points
- `duration-blocks` (uint): Loan duration in blocks
- `collateral-amount` (uint): STX collateral to lock

**Returns:** Loan identifier (uint)

**Validations:**
- Contract must not be paused
- Principal amount must be greater than zero
- Interest rate must not exceed maximum (10,000 basis points)
- Duration must be within allowed range (1-52,560 blocks)
- Sufficient balance for collateral transfer

**Example:**
```clarity
(contract-call? .lending-platform initiate-loan-request u1000000 u1000 u1440 u500000)
;; Requests 1M microSTX loan at 10% interest for 1,440 blocks with 500K collateral
```

#### settle-loan-repayment
Repays an active loan in full and releases collateral.

**Parameters:**
- `loan-identifier` (uint): ID of the loan to repay

**Returns:** Boolean success indicator

**Validations:**
- Must be called by borrower
- Loan must be in funded status
- Loan must not already be settled
- Sufficient balance for repayment transfer

#### cancel-pending-loan
Cancels an unfunded loan request and returns collateral.

**Parameters:**
- `loan-identifier` (uint): ID of the loan to cancel

**Returns:** Boolean success indicator

**Validations:**
- Must be called by borrower
- Loan must be in pending status

### Lender Functions

#### provide-loan-funding
Funds a pending loan request and activates the loan.

**Parameters:**
- `loan-identifier` (uint): ID of the loan to fund

**Returns:** Boolean success indicator

**Process:**
- Transfers loan amount to borrower
- Deducts and transfers platform fee to contract owner
- Updates loan status to funded
- Records funding block and calculates maturity date
- Updates lender statistics and credit score

**Validations:**
- Contract must not be paused
- Loan must be in pending status
- Lender cannot be the borrower
- Sufficient balance for loan amount transfer

#### execute-collateral-liquidation
Seizes collateral from an overdue loan and transfers to lender.

**Parameters:**
- `loan-identifier` (uint): ID of the loan to liquidate

**Returns:** Boolean success indicator

**Validations:**
- Contract must not be paused
- Loan must be in funded status
- Loan must be past maturity date
- Updates borrower default statistics

#### flag-loan-as-defaulted
Marks an overdue loan as defaulted without collateral seizure.

**Parameters:**
- `loan-identifier` (uint): ID of the loan to flag

**Returns:** Boolean success indicator

**Validations:**
- Loan must be in funded status
- Loan must be past maturity date

### Administrative Functions

#### toggle-platform-operations
Enables or disables platform operations (pause mechanism).

**Parameters:**
- `pause-status` (bool): True to pause, false to unpause

**Returns:** Boolean success indicator

**Access:** Contract owner only

#### execute-emergency-withdrawal
Withdraws STX from contract balance to owner address.

**Parameters:**
- `withdrawal-amount` (uint): Amount to withdraw

**Returns:** Boolean success indicator

**Validations:**
- Must be contract owner
- Amount must be greater than zero
- Amount must not exceed contract balance

**Access:** Contract owner only

#### modify-platform-fee-rate
Updates the platform fee rate.

**Parameters:**
- `updated-fee` (uint): New fee rate in basis points

**Returns:** Boolean success indicator

**Validations:**
- Must be contract owner
- Fee rate must not exceed 10% (1,000 basis points)

**Access:** Contract owner only

## Read-Only Functions

### retrieve-loan-details
Returns complete loan information for a given loan ID.

**Parameters:**
- `loan-identifier` (uint): Loan ID to query

**Returns:** Optional loan record with all fields

### retrieve-user-metrics
Returns comprehensive statistics for a given user.

**Parameters:**
- `user-address` (principal): User address to query

**Returns:** User metrics including borrowing/lending history and credit score

### verify-loan-active-status
Checks if a loan is currently active (pending or funded).

**Parameters:**
- `loan-identifier` (uint): Loan ID to check

**Returns:** Boolean indicating active status

### retrieve-platform-metrics
Returns aggregate platform statistics.

**Returns:** Object containing:
- Total number of loans originated
- Cumulative lending volume
- Total platform fees collected
- Next available loan ID
- Platform pause status

### retrieve-loan-status
Returns the current status code for a loan.

**Parameters:**
- `loan-identifier` (uint): Loan ID to query

**Returns:** Optional status code (u0-u4)

### compute-outstanding-debt
Calculates the total repayment amount due for an active loan.

**Parameters:**
- `loan-identifier` (uint): Loan ID to query

**Returns:** Optional uint representing total repayment due

### retrieve-current-block-height
Returns the current burn block height.

**Returns:** Current block height (uint)

### verify-loan-maturity-status
Checks if a loan has reached its maturity date.

**Parameters:**
- `loan-identifier` (uint): Loan ID to check

**Returns:** Boolean indicating if loan is past maturity

### retrieve-contract-balance
Returns the current STX balance held by the contract.

**Returns:** Contract balance in microSTX (uint)

## Interest Calculation

Interest is calculated using the following formula:

```
Interest = (Principal × Interest Rate × Duration) / 876,000

Total Repayment = Principal + Interest
```

The divisor 876,000 represents the approximate number of blocks in a year (assuming 10-minute Bitcoin blocks), converting the annual interest rate to the loan duration.

**Example:**
- Principal: 1,000,000 microSTX
- Interest Rate: 1,000 basis points (10%)
- Duration: 1,440 blocks (approximately 10 days)
- Interest: (1,000,000 × 1,000 × 1,440) / 876,000 = 1,643,835 microSTX
- Total Repayment: 1,001,643,835 microSTX

## Credit Score System

Credit scores range from 0 to 200, with initial score of 100.

**Score Adjustments:**
- Successful loan funding (as lender): +5 points (capped at 200)
- Loan default (as borrower): -20 points (floored at 0)

Credit scores provide reputation indicators but are not currently used as loan approval criteria.

## Events

The contract emits the following print events:

**loan-created**
```clarity
{event: "loan-created", loan-id: uint, borrower: principal, amount: uint}
```

**loan-funded**
```clarity
{event: "loan-funded", loan-id: uint, lender: principal}
```

**loan-repaid**
```clarity
{event: "loan-repaid", loan-id: uint, amount: uint}
```

**loan-liquidated**
```clarity
{event: "loan-liquidated", loan-id: uint, borrower: principal, lender: principal, collateral-seized: uint}
```