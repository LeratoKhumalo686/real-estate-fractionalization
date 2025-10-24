;; property-tokeniser
;; Converts real estate assets into divisible ownership tokens with legal compliance frameworks

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-property-exists (err u102))
(define-constant err-property-not-found (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-kyc-required (err u105))
(define-constant err-transfer-restricted (err u106))
(define-constant err-invalid-amount (err u107))
(define-constant err-not-accredited (err u108))
(define-constant err-property-inactive (err u109))

;; Data Variables
(define-data-var property-id-nonce uint u0)
(define-data-var platform-fee-percentage uint u250) ;; 2.5% in basis points

;; Data Maps
(define-map properties
  { property-id: uint }
  {
    owner: principal,
    total-tokens: uint,
    tokens-issued: uint,
    value-per-token: uint,
    property-address: (string-ascii 256),
    documentation-hash: (string-ascii 64),
    is-active: bool,
    created-at: uint
  }
)

(define-map token-balances
  { property-id: uint, holder: principal }
  { balance: uint }
)

(define-map kyc-status
  { investor: principal }
  { 
    is-verified: bool,
    is-accredited: bool,
    verification-date: uint
  }
)

(define-map transfer-restrictions
  { property-id: uint }
  {
    min-holding-period: uint,
    accredited-only: bool,
    max-investors: uint,
    current-investors: uint
  }
)

(define-map investor-purchase-date
  { property-id: uint, holder: principal }
  { purchase-date: uint }
)

(define-map voting-rights
  { property-id: uint, holder: principal }
  { voting-power: uint }
)

;; Property Management Functions

(define-public (create-property
  (total-tokens uint)
  (value-per-token uint)
  (property-address (string-ascii 256))
  (documentation-hash (string-ascii 64))
  (min-holding-period uint)
  (accredited-only bool)
  (max-investors uint)
)
  (let
    (
      (new-property-id (+ (var-get property-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> total-tokens u0) err-invalid-amount)
    (asserts! (> value-per-token u0) err-invalid-amount)
    
    (map-set properties
      { property-id: new-property-id }
      {
        owner: tx-sender,
        total-tokens: total-tokens,
        tokens-issued: u0,
        value-per-token: value-per-token,
        property-address: property-address,
        documentation-hash: documentation-hash,
        is-active: true,
        created-at: stacks-block-height
      }
    )
    
    (map-set transfer-restrictions
      { property-id: new-property-id }
      {
        min-holding-period: min-holding-period,
        accredited-only: accredited-only,
        max-investors: max-investors,
        current-investors: u0
      }
    )
    
    (var-set property-id-nonce new-property-id)
    (ok new-property-id)
  )
)

(define-public (mint-tokens (property-id uint) (recipient principal) (amount uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-property-not-found))
      (current-balance (default-to u0 (get balance (map-get? token-balances { property-id: property-id, holder: recipient }))))
      (kyc-info (unwrap! (map-get? kyc-status { investor: recipient }) err-kyc-required))
      (restrictions (unwrap! (map-get? transfer-restrictions { property-id: property-id }) err-property-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-not-authorized)
    (asserts! (get is-active property) err-property-inactive)
    (asserts! (get is-verified kyc-info) err-kyc-required)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Check accreditation requirement
    (asserts! (or (not (get accredited-only restrictions)) (get is-accredited kyc-info)) err-not-accredited)
    
    ;; Check if minting would exceed total tokens
    (asserts! (<= (+ (get tokens-issued property) amount) (get total-tokens property)) err-invalid-amount)
    
    ;; Update token balance
    (map-set token-balances
      { property-id: property-id, holder: recipient }
      { balance: (+ current-balance amount) }
    )
    
    ;; Update tokens issued
    (map-set properties
      { property-id: property-id }
      (merge property { tokens-issued: (+ (get tokens-issued property) amount) })
    )
    
    ;; Set purchase date if first purchase
    (if (is-eq current-balance u0)
      (begin
        (map-set investor-purchase-date
          { property-id: property-id, holder: recipient }
          { purchase-date: stacks-block-height }
        )
        ;; Increment investor count
        (map-set transfer-restrictions
          { property-id: property-id }
          (merge restrictions { current-investors: (+ (get current-investors restrictions) u1) })
        )
      )
      true
    )
    
    ;; Set voting rights proportional to ownership
    (map-set voting-rights
      { property-id: property-id, holder: recipient }
      { voting-power: (+ current-balance amount) }
    )
    
    (ok amount)
  )
)

(define-public (transfer-tokens (property-id uint) (sender principal) (recipient principal) (amount uint))
  (let
    (
      (sender-balance (default-to u0 (get balance (map-get? token-balances { property-id: property-id, holder: sender }))))
      (recipient-balance (default-to u0 (get balance (map-get? token-balances { property-id: property-id, holder: recipient }))))
      (property (unwrap! (map-get? properties { property-id: property-id }) err-property-not-found))
      (restrictions (unwrap! (map-get? transfer-restrictions { property-id: property-id }) err-property-not-found))
      (purchase-date (unwrap! (map-get? investor-purchase-date { property-id: property-id, holder: sender }) err-transfer-restricted))
      (recipient-kyc (unwrap! (map-get? kyc-status { investor: recipient }) err-kyc-required))
    )
    (asserts! (is-eq tx-sender sender) err-not-authorized)
    (asserts! (get is-active property) err-property-inactive)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (get is-verified recipient-kyc) err-kyc-required)
    
    ;; Check holding period
    (asserts! (>= (- stacks-block-height (get purchase-date purchase-date)) (get min-holding-period restrictions)) err-transfer-restricted)
    
    ;; Check accreditation if required
    (asserts! (or (not (get accredited-only restrictions)) (get is-accredited recipient-kyc)) err-not-accredited)
    
    ;; Update balances
    (map-set token-balances
      { property-id: property-id, holder: sender }
      { balance: (- sender-balance amount) }
    )
    
    (map-set token-balances
      { property-id: property-id, holder: recipient }
      { balance: (+ recipient-balance amount) }
    )
    
    ;; Update voting rights
    (map-set voting-rights
      { property-id: property-id, holder: sender }
      { voting-power: (- sender-balance amount) }
    )
    
    (map-set voting-rights
      { property-id: property-id, holder: recipient }
      { voting-power: (+ recipient-balance amount) }
    )
    
    ;; Set purchase date for recipient if first purchase
    (if (is-eq recipient-balance u0)
      (map-set investor-purchase-date
        { property-id: property-id, holder: recipient }
        { purchase-date: stacks-block-height }
      )
      true
    )
    
    (ok amount)
  )
)

;; KYC/Accreditation Functions

(define-public (verify-investor (investor principal) (is-accredited bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set kyc-status
      { investor: investor }
      {
        is-verified: true,
        is-accredited: is-accredited,
        verification-date: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (revoke-kyc (investor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set kyc-status
      { investor: investor }
      {
        is-verified: false,
        is-accredited: false,
        verification-date: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Property Management

(define-public (update-property-status (property-id uint) (is-active bool))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-property-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-not-authorized)
    (map-set properties
      { property-id: property-id }
      (merge property { is-active: is-active })
    )
    (ok true)
  )
)

(define-public (update-documentation (property-id uint) (new-hash (string-ascii 64)))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-property-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-not-authorized)
    (map-set properties
      { property-id: property-id }
      (merge property { documentation-hash: new-hash })
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-property-info (property-id uint))
  (map-get? properties { property-id: property-id })
)

(define-read-only (get-token-balance (property-id uint) (holder principal))
  (default-to u0 (get balance (map-get? token-balances { property-id: property-id, holder: holder })))
)

(define-read-only (get-kyc-status (investor principal))
  (map-get? kyc-status { investor: investor })
)

(define-read-only (get-voting-power (property-id uint) (holder principal))
  (default-to u0 (get voting-power (map-get? voting-rights { property-id: property-id, holder: holder })))
)

(define-read-only (get-transfer-restrictions (property-id uint))
  (map-get? transfer-restrictions { property-id: property-id })
)

(define-read-only (get-platform-fee)
  (var-get platform-fee-percentage)
)

;; title: property-tokeniser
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

