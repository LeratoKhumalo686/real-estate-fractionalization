;; income-distributor
;; Collects monthly rental payments and automatically distributes net income to token holders

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-authorized (err u201))
(define-constant err-property-not-found (err u202))
(define-constant err-insufficient-funds (err u203))
(define-constant err-invalid-amount (err u204))
(define-constant err-no-income-available (err u205))
(define-constant err-already-claimed (err u206))
(define-constant err-distribution-not-ready (err u207))
(define-constant err-invalid-expense (err u208))

;; Data Variables
(define-data-var distribution-period-nonce uint u0)
(define-data-var management-fee-percentage uint u500) ;; 5% in basis points
(define-data-var minimum-reserve-percentage uint u1000) ;; 10% in basis points

;; Data Maps
(define-map property-income
  { property-id: uint }
  {
    total-collected: uint,
    total-distributed: uint,
    total-expenses: uint,
    reserve-balance: uint,
    last-distribution-block: uint,
    property-manager: principal
  }
)

(define-map distribution-periods
  { property-id: uint, period-id: uint }
  {
    gross-income: uint,
    expenses: uint,
    net-income: uint,
    total-tokens: uint,
    per-token-amount: uint,
    distribution-block: uint,
    is-finalized: bool
  }
)

(define-map investor-claims
  { property-id: uint, period-id: uint, investor: principal }
  {
    amount: uint,
    claimed: bool,
    claim-block: uint
  }
)

(define-map property-expenses
  { property-id: uint, expense-id: uint }
  {
    expense-type: (string-ascii 64),
    amount: uint,
    description: (string-ascii 256),
    recorded-at: uint,
    approved-by: principal
  }
)

(define-map expense-nonce
  { property-id: uint }
  { nonce: uint }
)

(define-map reserve-fund-allocations
  { property-id: uint, allocation-id: uint }
  {
    amount: uint,
    purpose: (string-ascii 128),
    allocated-at: uint,
    is-spent: bool
  }
)

(define-map allocation-nonce
  { property-id: uint }
  { nonce: uint }
)

;; Property Registration

(define-public (register-property (property-id uint) (property-manager principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set property-income
      { property-id: property-id }
      {
        total-collected: u0,
        total-distributed: u0,
        total-expenses: u0,
        reserve-balance: u0,
        last-distribution-block: stacks-block-height,
        property-manager: property-manager
      }
    )
    (map-set expense-nonce { property-id: property-id } { nonce: u0 })
    (map-set allocation-nonce { property-id: property-id } { nonce: u0 })
    (ok true)
  )
)

;; Income Collection

(define-public (collect-rental-income (property-id uint) (amount uint))
  (let
    (
      (property (unwrap! (map-get? property-income { property-id: property-id }) err-property-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get property-manager property))) err-not-authorized)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set property-income
      { property-id: property-id }
      (merge property { total-collected: (+ (get total-collected property) amount) })
    )
    (ok amount)
  )
)

;; Expense Management

(define-public (record-expense 
  (property-id uint)
  (expense-type (string-ascii 64))
  (amount uint)
  (description (string-ascii 256))
)
  (let
    (
      (property (unwrap! (map-get? property-income { property-id: property-id }) err-property-not-found))
      (current-nonce (default-to u0 (get nonce (map-get? expense-nonce { property-id: property-id }))))
      (new-expense-id (+ current-nonce u1))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get property-manager property))) err-not-authorized)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set property-expenses
      { property-id: property-id, expense-id: new-expense-id }
      {
        expense-type: expense-type,
        amount: amount,
        description: description,
        recorded-at: stacks-block-height,
        approved-by: tx-sender
      }
    )
    
    (map-set expense-nonce
      { property-id: property-id }
      { nonce: new-expense-id }
    )
    
    (map-set property-income
      { property-id: property-id }
      (merge property { total-expenses: (+ (get total-expenses property) amount) })
    )
    
    (ok new-expense-id)
  )
)

;; Distribution Functions

(define-public (prepare-distribution
  (property-id uint)
  (gross-income uint)
  (expenses uint)
  (total-tokens uint)
)
  (let
    (
      (property (unwrap! (map-get? property-income { property-id: property-id }) err-property-not-found))
      (new-period-id (+ (var-get distribution-period-nonce) u1))
      (net-income (- gross-income expenses))
      (management-fee (/ (* net-income (var-get management-fee-percentage)) u10000))
      (reserve-amount (/ (* net-income (var-get minimum-reserve-percentage)) u10000))
      (distributable-amount (- (- net-income management-fee) reserve-amount))
      (per-token-amount (/ distributable-amount total-tokens))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get property-manager property))) err-not-authorized)
    (asserts! (> gross-income u0) err-invalid-amount)
    (asserts! (> total-tokens u0) err-invalid-amount)
    (asserts! (>= gross-income expenses) err-invalid-amount)
    
    (map-set distribution-periods
      { property-id: property-id, period-id: new-period-id }
      {
        gross-income: gross-income,
        expenses: expenses,
        net-income: net-income,
        total-tokens: total-tokens,
        per-token-amount: per-token-amount,
        distribution-block: stacks-block-height,
        is-finalized: true
      }
    )
    
    ;; Update reserve balance
    (map-set property-income
      { property-id: property-id }
      (merge property { 
        reserve-balance: (+ (get reserve-balance property) reserve-amount),
        last-distribution-block: stacks-block-height
      })
    )
    
    (var-set distribution-period-nonce new-period-id)
    (ok new-period-id)
  )
)

(define-public (claim-income (property-id uint) (period-id uint) (investor principal) (token-balance uint))
  (let
    (
      (distribution (unwrap! (map-get? distribution-periods { property-id: property-id, period-id: period-id }) err-property-not-found))
      (existing-claim (map-get? investor-claims { property-id: property-id, period-id: period-id, investor: investor }))
      (claim-amount (* (get per-token-amount distribution) token-balance))
    )
    (asserts! (get is-finalized distribution) err-distribution-not-ready)
    (asserts! (is-none existing-claim) err-already-claimed)
    (asserts! (> claim-amount u0) err-no-income-available)
    
    (map-set investor-claims
      { property-id: property-id, period-id: period-id, investor: investor }
      {
        amount: claim-amount,
        claimed: true,
        claim-block: stacks-block-height
      }
    )
    
    (ok claim-amount)
  )
)

;; Reserve Fund Management

(define-public (allocate-reserve-funds
  (property-id uint)
  (amount uint)
  (purpose (string-ascii 128))
)
  (let
    (
      (property (unwrap! (map-get? property-income { property-id: property-id }) err-property-not-found))
      (current-alloc-nonce (default-to u0 (get nonce (map-get? allocation-nonce { property-id: property-id }))))
      (new-allocation-id (+ current-alloc-nonce u1))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get property-manager property))) err-not-authorized)
    (asserts! (>= (get reserve-balance property) amount) err-insufficient-funds)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set reserve-fund-allocations
      { property-id: property-id, allocation-id: new-allocation-id }
      {
        amount: amount,
        purpose: purpose,
        allocated-at: stacks-block-height,
        is-spent: false
      }
    )
    
    (map-set allocation-nonce
      { property-id: property-id }
      { nonce: new-allocation-id }
    )
    
    (map-set property-income
      { property-id: property-id }
      (merge property { reserve-balance: (- (get reserve-balance property) amount) })
    )
    
    (ok new-allocation-id)
  )
)

(define-public (mark-allocation-spent (property-id uint) (allocation-id uint))
  (let
    (
      (property (unwrap! (map-get? property-income { property-id: property-id }) err-property-not-found))
      (allocation (unwrap! (map-get? reserve-fund-allocations { property-id: property-id, allocation-id: allocation-id }) err-property-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get property-manager property))) err-not-authorized)
    (map-set reserve-fund-allocations
      { property-id: property-id, allocation-id: allocation-id }
      (merge allocation { is-spent: true })
    )
    (ok true)
  )
)

;; Administrative Functions

(define-public (update-management-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u2000) err-invalid-amount) ;; Max 20%
    (var-set management-fee-percentage new-fee)
    (ok true)
  )
)

(define-public (update-reserve-percentage (new-percentage uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-percentage u3000) err-invalid-amount) ;; Max 30%
    (var-set minimum-reserve-percentage new-percentage)
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-property-income-info (property-id uint))
  (map-get? property-income { property-id: property-id })
)

(define-read-only (get-distribution-info (property-id uint) (period-id uint))
  (map-get? distribution-periods { property-id: property-id, period-id: period-id })
)

(define-read-only (get-claim-status (property-id uint) (period-id uint) (investor principal))
  (map-get? investor-claims { property-id: property-id, period-id: period-id, investor: investor })
)

(define-read-only (get-expense-details (property-id uint) (expense-id uint))
  (map-get? property-expenses { property-id: property-id, expense-id: expense-id })
)

(define-read-only (get-reserve-allocation (property-id uint) (allocation-id uint))
  (map-get? reserve-fund-allocations { property-id: property-id, allocation-id: allocation-id })
)

(define-read-only (get-management-fee)
  (var-get management-fee-percentage)
)

(define-read-only (get-reserve-percentage)
  (var-get minimum-reserve-percentage)
)

;; title: income-distributor
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

