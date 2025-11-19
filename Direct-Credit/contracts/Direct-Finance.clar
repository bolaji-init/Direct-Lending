;; Decentralized Peer-to-Peer Lending Platform
;; A comprehensive smart contract enabling direct lending between users with collateral management, automated liquidations, reputation tracking, and platform fee collection

(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-LOAN-RECORD-NOT-FOUND (err u101))
(define-constant ERR-LOAN-ALREADY-FUNDED (err u102))
(define-constant ERR-LOAN-NOT-ACTIVE (err u103))
(define-constant ERR-INSUFFICIENT-BALANCE (err u104))
(define-constant ERR-LOAN-PAYMENT-OVERDUE (err u105))
(define-constant ERR-LOAN-NOT-OVERDUE (err u106))
(define-constant ERR-LOAN-ALREADY-SETTLED (err u107))
(define-constant ERR-INVALID-LOAN-AMOUNT (err u108))
(define-constant ERR-INVALID-LOAN-PERIOD (err u109))
(define-constant ERR-INVALID-INTEREST-PERCENTAGE (err u110))
(define-constant ERR-COLLATERAL-BELOW-MINIMUM (err u111))
(define-constant ERR-LOAN-IN-DEFAULT (err u112))

(define-constant contract-owner tx-sender)
(define-constant platform-fee-rate u500)
(define-constant max-interest-rate u10000)
(define-constant min-loan-duration u1)
(define-constant max-loan-duration u52560)
(define-constant liquidation-threshold u12000)

(define-data-var next-loan-identifier uint u1)
(define-data-var total-loans-originated uint u0)
(define-data-var cumulative-lending-volume uint u0)
(define-data-var accumulated-platform-fees uint u0)
(define-data-var platform-operational-status bool false)

(define-constant loan-status-pending u0)
(define-constant loan-status-funded u1)
(define-constant loan-status-repaid u2)
(define-constant loan-status-defaulted u3)
(define-constant loan-status-liquidated u4)

(define-map loan-registry
    uint
    {
        borrower-address: principal,
        lender-address: (optional principal),
        principal-amount: uint,
        annual-interest-rate: uint,
        loan-period-blocks: uint,
        collateral-locked: uint,
        collateral-asset: (optional principal),
        origination-block: uint,
        funding-block: (optional uint),
        maturity-block: (optional uint),
        settlement-block: (optional uint),
        current-status: uint,
        total-repayment-due: uint
    }
)

(define-map borrower-lender-metrics
    principal
    {
        total-amount-borrowed: uint,
        total-amount-lent: uint,
        number-loans-received: uint,
        number-loans-provided: uint,
        default-count: uint,
        creditworthiness-score: uint
    }
)

(define-map secured-collateral-ledger
    {loan-identifier: uint, collateral-provider: principal}
    {locked-amount: uint, asset-contract: (optional principal)}
)

(define-map loan-transaction-history
    {loan-identifier: uint, transaction-identifier: uint}
    {transaction-amount: uint, block-height: uint, transaction-category: (string-ascii 20)}
)

(define-private (log-loan-origination (loan-identifier uint) (borrower-address principal) (principal-amount uint))
    (print {
        event: "loan-created",
        loan-id: loan-identifier,
        borrower: borrower-address,
        amount: principal-amount
    })
)

(define-private (log-loan-funding (loan-identifier uint) (lender-address principal))
    (print {
        event: "loan-funded",
        loan-id: loan-identifier,
        lender: lender-address
    })
)

(define-private (log-loan-settlement (loan-identifier uint) (repayment-amount uint))
    (print {
        event: "loan-repaid",
        loan-id: loan-identifier,
        amount: repayment-amount
    })
)

(define-private (verify-contract-ownership)
    (is-eq tx-sender contract-owner)
)

(define-private (select-minimum (value-a uint) (value-b uint))
    (if (<= value-a value-b) value-a value-b)
)

(define-private (select-maximum (value-a uint) (value-b uint))
    (if (>= value-a value-b) value-a value-b)
)

(define-private (compute-interest-charge (principal-amount uint) (interest-percentage uint) (duration-blocks uint))
    (let ((interest-calculation (* (* principal-amount interest-percentage) duration-blocks)))
        (/ interest-calculation u876000)
    )
)

(define-private (compute-total-repayment-amount (principal-amount uint) (interest-percentage uint) (duration-blocks uint))
    (+ principal-amount (compute-interest-charge principal-amount interest-percentage duration-blocks))
)

(define-private (check-loan-maturity (loan-identifier uint))
    (match (map-get? loan-registry loan-identifier)
        loan-details 
        (match (get maturity-block loan-details)
            maturity-date (>= burn-block-height maturity-date)
            false
        )
        false
    )
)

(define-private (update-borrower-statistics (user-address principal) (borrowed-amount uint))
    (let ((existing-metrics (default-to 
            {total-amount-borrowed: u0, total-amount-lent: u0, number-loans-received: u0, number-loans-provided: u0, default-count: u0, creditworthiness-score: u100}
            (map-get? borrower-lender-metrics user-address))))
        (map-set borrower-lender-metrics user-address
            (merge existing-metrics {
                total-amount-borrowed: (+ (get total-amount-borrowed existing-metrics) borrowed-amount),
                number-loans-received: (+ (get number-loans-received existing-metrics) u1)
            })
        )
    )
)

(define-private (update-lender-statistics (user-address principal) (lent-amount uint))
    (let ((existing-metrics (default-to 
            {total-amount-borrowed: u0, total-amount-lent: u0, number-loans-received: u0, number-loans-provided: u0, default-count: u0, creditworthiness-score: u100}
            (map-get? borrower-lender-metrics user-address))))
        (map-set borrower-lender-metrics user-address
            (merge existing-metrics {
                total-amount-lent: (+ (get total-amount-lent existing-metrics) lent-amount),
                number-loans-provided: (+ (get number-loans-provided existing-metrics) u1),
                creditworthiness-score: (select-minimum u200 (+ (get creditworthiness-score existing-metrics) u5))
            })
        )
    )
)

(define-private (update-default-penalty-statistics (user-address principal))
    (let ((existing-metrics (default-to 
            {total-amount-borrowed: u0, total-amount-lent: u0, number-loans-received: u0, number-loans-provided: u0, default-count: u0, creditworthiness-score: u100}
            (map-get? borrower-lender-metrics user-address))))
        (map-set borrower-lender-metrics user-address
            (merge existing-metrics {
                default-count: (+ (get default-count existing-metrics) u1),
                creditworthiness-score: (if (>= (get creditworthiness-score existing-metrics) u20) 
                    (- (get creditworthiness-score existing-metrics) u20) u0)
            })
        )
    )
)

(define-public (initiate-loan-request (principal-amount uint) (interest-percentage uint) (duration-blocks uint) (collateral-amount uint))
    (let ((loan-identifier (var-get next-loan-identifier)))
        (asserts! (not (var-get platform-operational-status)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (> principal-amount u0) ERR-INVALID-LOAN-AMOUNT)
        (asserts! (<= interest-percentage max-interest-rate) ERR-INVALID-INTEREST-PERCENTAGE)
        (asserts! (and (>= duration-blocks min-loan-duration) (<= duration-blocks max-loan-duration)) ERR-INVALID-LOAN-PERIOD)
        (if (> collateral-amount u0)
            (try! (stx-transfer? collateral-amount tx-sender (as-contract tx-sender)))
            true
        )
        (map-set loan-registry loan-identifier {
            borrower-address: tx-sender,
            lender-address: none,
            principal-amount: principal-amount,
            annual-interest-rate: interest-percentage,
            loan-period-blocks: duration-blocks,
            collateral-locked: collateral-amount,
            collateral-asset: none,
            origination-block: burn-block-height,
            funding-block: none,
            maturity-block: none,
            settlement-block: none,
            current-status: loan-status-pending,
            total-repayment-due: (compute-total-repayment-amount principal-amount interest-percentage duration-blocks)
        })
        (if (> collateral-amount u0)
            (map-set secured-collateral-ledger {loan-identifier: loan-identifier, collateral-provider: tx-sender}
                {locked-amount: collateral-amount, asset-contract: none})
            true
        )
        (var-set next-loan-identifier (+ loan-identifier u1))
        (var-set total-loans-originated (+ (var-get total-loans-originated) u1))
        (update-borrower-statistics tx-sender principal-amount)
        (log-loan-origination loan-identifier tx-sender principal-amount)
        (ok loan-identifier)
    )
)

(define-public (provide-loan-funding (loan-identifier uint))
    (let ((loan-details (unwrap! (map-get? loan-registry loan-identifier) ERR-LOAN-RECORD-NOT-FOUND)))
        (asserts! (not (var-get platform-operational-status)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq (get current-status loan-details) loan-status-pending) ERR-LOAN-ALREADY-FUNDED)
        (asserts! (not (is-eq tx-sender (get borrower-address loan-details))) ERR-UNAUTHORIZED-ACCESS)
        (let ((requested-amount (get principal-amount loan-details))
              (platform-fee-amount (/ (* requested-amount platform-fee-rate) u10000))
              (net-borrower-receives (- requested-amount platform-fee-amount))
              (maturity-date (+ burn-block-height (get loan-period-blocks loan-details))))
            (try! (stx-transfer? requested-amount tx-sender (get borrower-address loan-details)))
            (try! (stx-transfer? platform-fee-amount (get borrower-address loan-details) contract-owner))
            (map-set loan-registry loan-identifier
                (merge loan-details {
                    lender-address: (some tx-sender),
                    funding-block: (some burn-block-height),
                    maturity-block: (some maturity-date),
                    current-status: loan-status-funded
                })
            )
            (var-set cumulative-lending-volume (+ (var-get cumulative-lending-volume) requested-amount))
            (var-set accumulated-platform-fees (+ (var-get accumulated-platform-fees) platform-fee-amount))
            (update-lender-statistics tx-sender requested-amount)
            (log-loan-funding loan-identifier tx-sender)
            (ok true)
        )
    )
)

(define-public (settle-loan-repayment (loan-identifier uint))
    (let ((loan-details (unwrap! (map-get? loan-registry loan-identifier) ERR-LOAN-RECORD-NOT-FOUND)))
        (asserts! (not (var-get platform-operational-status)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq tx-sender (get borrower-address loan-details)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq (get current-status loan-details) loan-status-funded) ERR-LOAN-NOT-ACTIVE)
        (asserts! (is-none (get settlement-block loan-details)) ERR-LOAN-ALREADY-SETTLED)
        (let ((lender-principal (unwrap! (get lender-address loan-details) ERR-LOAN-NOT-ACTIVE))
              (full-repayment-amount (get total-repayment-due loan-details))
              (locked-collateral (get collateral-locked loan-details)))
            (try! (stx-transfer? full-repayment-amount tx-sender lender-principal))
            (if (> locked-collateral u0)
                (try! (as-contract (stx-transfer? locked-collateral tx-sender (get borrower-address loan-details))))
                true
            )
            (map-set loan-registry loan-identifier
                (merge loan-details {
                    current-status: loan-status-repaid,
                    settlement-block: (some burn-block-height)
                })
            )
            (map-delete secured-collateral-ledger {loan-identifier: loan-identifier, collateral-provider: (get borrower-address loan-details)})
            (log-loan-settlement loan-identifier full-repayment-amount)
            (ok true)
        )
    )
)

(define-public (execute-collateral-liquidation (loan-identifier uint))
    (let ((loan-details (unwrap! (map-get? loan-registry loan-identifier) ERR-LOAN-RECORD-NOT-FOUND)))
        (asserts! (not (var-get platform-operational-status)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq (get current-status loan-details) loan-status-funded) ERR-LOAN-NOT-ACTIVE)
        (asserts! (check-loan-maturity loan-identifier) ERR-LOAN-NOT-OVERDUE)
        (let ((lender-principal (unwrap! (get lender-address loan-details) ERR-LOAN-NOT-ACTIVE))
              (seized-collateral (get collateral-locked loan-details))
              (defaulted-borrower (get borrower-address loan-details)))
            (if (> seized-collateral u0)
                (try! (as-contract (stx-transfer? seized-collateral tx-sender lender-principal)))
                true
            )
            (map-set loan-registry loan-identifier
                (merge loan-details {
                    current-status: loan-status-liquidated
                })
            )
            (update-default-penalty-statistics defaulted-borrower)
            (map-delete secured-collateral-ledger {loan-identifier: loan-identifier, collateral-provider: defaulted-borrower})
            (print {
                event: "loan-liquidated",
                loan-id: loan-identifier,
                borrower: defaulted-borrower,
                lender: lender-principal,
                collateral-seized: seized-collateral
            })
            (ok true)
        )
    )
)

(define-public (flag-loan-as-defaulted (loan-identifier uint))
    (let ((loan-details (unwrap! (map-get? loan-registry loan-identifier) ERR-LOAN-RECORD-NOT-FOUND)))
        (asserts! (not (var-get platform-operational-status)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq (get current-status loan-details) loan-status-funded) ERR-LOAN-NOT-ACTIVE)
        (asserts! (check-loan-maturity loan-identifier) ERR-LOAN-NOT-OVERDUE)
        (map-set loan-registry loan-identifier
            (merge loan-details {
                current-status: loan-status-defaulted
            })
        )
        (update-default-penalty-statistics (get borrower-address loan-details))
        (ok true)
    )
)

(define-public (cancel-pending-loan (loan-identifier uint))
    (let ((loan-details (unwrap! (map-get? loan-registry loan-identifier) ERR-LOAN-RECORD-NOT-FOUND)))
        (asserts! (not (var-get platform-operational-status)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq tx-sender (get borrower-address loan-details)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq (get current-status loan-details) loan-status-pending) ERR-LOAN-ALREADY-FUNDED)
        (let ((returned-collateral (get collateral-locked loan-details)))
            (if (> returned-collateral u0)
                (try! (as-contract (stx-transfer? returned-collateral tx-sender (get borrower-address loan-details))))
                true
            )
            (map-delete loan-registry loan-identifier)
            (map-delete secured-collateral-ledger {loan-identifier: loan-identifier, collateral-provider: (get borrower-address loan-details)})
            (ok true)
        )
    )
)

(define-read-only (retrieve-loan-details (loan-identifier uint))
    (map-get? loan-registry loan-identifier)
)

(define-read-only (retrieve-user-metrics (user-address principal))
    (default-to 
        {total-amount-borrowed: u0, total-amount-lent: u0, number-loans-received: u0, number-loans-provided: u0, default-count: u0, creditworthiness-score: u100}
        (map-get? borrower-lender-metrics user-address)
    )
)

(define-read-only (verify-loan-active-status (loan-identifier uint))
    (match (map-get? loan-registry loan-identifier)
        loan-details (or (is-eq (get current-status loan-details) loan-status-pending)
                     (is-eq (get current-status loan-details) loan-status-funded))
        false
    )
)

(define-read-only (retrieve-platform-metrics)
    {
        total-loans: (var-get total-loans-originated),
        total-volume: (var-get cumulative-lending-volume),
        platform-fees: (var-get accumulated-platform-fees),
        next-loan-id: (var-get next-loan-identifier),
        contract-paused: (var-get platform-operational-status)
    }
)

(define-read-only (retrieve-loan-status (loan-identifier uint))
    (match (map-get? loan-registry loan-identifier)
        loan-details (some (get current-status loan-details))
        none
    )
)

(define-read-only (compute-outstanding-debt (loan-identifier uint))
    (match (map-get? loan-registry loan-identifier)
        loan-details
        (if (is-eq (get current-status loan-details) loan-status-funded)
            (some (get total-repayment-due loan-details))
            none
        )
        none
    )
)

(define-read-only (retrieve-current-block-height)
    burn-block-height
)

(define-read-only (verify-loan-maturity-status (loan-identifier uint))
    (match (map-get? loan-registry loan-identifier)
        loan-details
        (match (get maturity-block loan-details)
            maturity-date (>= burn-block-height maturity-date)
            false
        )
        false
    )
)

(define-read-only (retrieve-contract-balance)
    (stx-get-balance (as-contract tx-sender))
)

(define-public (toggle-platform-operations (pause-status bool))
    (begin
        (asserts! (verify-contract-ownership) ERR-UNAUTHORIZED-ACCESS)
        (var-set platform-operational-status pause-status)
        (ok true)
    )
)

(define-public (execute-emergency-withdrawal (withdrawal-amount uint))
    (let ((available-balance (stx-get-balance (as-contract tx-sender))))
        (asserts! (verify-contract-ownership) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (> withdrawal-amount u0) ERR-INVALID-LOAN-AMOUNT)
        (asserts! (<= withdrawal-amount available-balance) ERR-INSUFFICIENT-BALANCE)
        (try! (as-contract (stx-transfer? withdrawal-amount tx-sender contract-owner)))
        (ok true)
    )
)

(define-public (modify-platform-fee-rate (updated-fee uint))
    (begin
        (asserts! (verify-contract-ownership) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (<= updated-fee u1000) ERR-INVALID-LOAN-AMOUNT)
        (ok true)
    )
)