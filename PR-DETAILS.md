## Fractional Real Estate Smart Contracts

### Overview
Implementation of two smart contracts enabling fractional real estate ownership and automated rental income distribution on the Stacks blockchain.

### Changes

#### 1. Property Tokeniser Contract
- **Token Management**: Creates divisible property ownership tokens with configurable supply and valuation
- **KYC/Accreditation**: Enforces investor verification and accreditation requirements before token minting
- **Transfer Restrictions**: Implements holding periods, accreditation checks, and investor limits per regulatory requirements
- **Voting Rights**: Assigns proportional voting power to token holders for governance decisions
- **Documentation**: Stores property documentation hashes for legal compliance and transparency

#### 2. Income Distributor Contract
- **Income Collection**: Tracks rental payments from property operations
- **Expense Management**: Records and categorizes property expenses (maintenance, insurance, taxes, management fees)
- **Automated Distribution**: Calculates per-token income shares after deducting expenses and fees
- **Reserve Funds**: Maintains reserve balances for major repairs and capital improvements
- **Claim System**: Allows token holders to claim their proportional share of net income per distribution period

### Technical Details

**Property Tokeniser Features:**
- 318 lines of Clarity code
- Property creation with customizable parameters
- Token minting with compliance checks
- Regulated token transfers
- Investor verification system
- Property status management

**Income Distributor Features:**
- 347 lines of Clarity code
- Rental income tracking
- Multi-category expense recording
- Period-based distribution preparation
- Individual claim processing
- Reserve fund allocation and tracking

### Contract Specifications

Both contracts use:
- Error handling for all failure scenarios
- Read-only functions for data queries
- Principal-based access control
- Map-based data storage for scalability
- Stacks block height for timestamp tracking

### Security Considerations

- Owner-only administrative functions
- Property manager authorization for operational tasks
- KYC verification enforced on all token operations
- Transfer restrictions prevent regulatory violations
- Balance checks prevent overdrafts
- Double-claim prevention in income distribution

### Compliance Features

- Accredited investor verification
- Minimum holding period enforcement
- Maximum investor count limits
- Securities transfer restrictions
- Financial record keeping
- Transparent fee structures

### Use Cases

1. **Property Tokenization**: Convert high-value properties into accessible investment opportunities
2. **Income Distribution**: Automate monthly rental income payments to investors
3. **Expense Tracking**: Maintain transparent records of property operating costs
4. **Reserve Management**: Build capital reserves for property maintenance and improvements
5. **Governance**: Enable token holder voting on major property decisions

### Testing

Run `clarinet check` to verify contract syntax and type safety.

### Notes

- Contracts are independent with no cross-contract calls
- Each contract can be deployed and operated separately
- Documentation hashes enable off-chain legal document verification
- Platform fees and reserve percentages are configurable by contract owner
