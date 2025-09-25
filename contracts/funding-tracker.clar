;; Funding Tracker Smart Contract
;; Manages campaign donations, spending records, and transparency reporting

;; Constants for error codes and limits
(define-constant ERR_UNAUTHORIZED (err u501))
(define-constant ERR_INVALID_AMOUNT (err u502))
(define-constant ERR_CAMPAIGN_NOT_FOUND (err u503))
(define-constant ERR_CAMPAIGN_INACTIVE (err u504))
(define-constant ERR_DONATION_LIMIT_EXCEEDED (err u505))
(define-constant ERR_INSUFFICIENT_FUNDS (err u506))
(define-constant ERR_INVALID_CATEGORY (err u507))
(define-constant ERR_TRANSACTION_NOT_FOUND (err u508))

;; Donation and spending limits
(define-constant MAX_INDIVIDUAL_DONATION u1000000) ;; 1M microSTX
(define-constant MIN_DONATION_AMOUNT u1000) ;; 1K microSTX (0.001 STX)
(define-constant MAX_DESCRIPTION_LENGTH u200)

;; Transaction types
(define-constant TYPE_DONATION u1)
(define-constant TYPE_EXPENSE u2)
(define-constant TYPE_REFUND u3)

;; Expense categories
(define-constant CATEGORY_ADVERTISING u1)
(define-constant CATEGORY_EVENTS u2)
(define-constant CATEGORY_STAFF u3)
(define-constant CATEGORY_MATERIALS u4)
(define-constant CATEGORY_TRAVEL u5)
(define-constant CATEGORY_OTHER u6)

;; Contract deployer (admin)
(define-data-var contract-admin principal tx-sender)

;; Transaction counter for unique IDs
(define-data-var transaction-counter uint u0)

;; Total platform statistics
(define-data-var total-donations uint u0)
(define-data-var total-expenses uint u0)
(define-data-var total-campaigns uint u0)

;; Campaign manager contract (would be set to actual contract address)
(define-data-var campaign-manager-contract principal tx-sender)

;; Data structure for individual transactions
(define-map transactions
    uint ;; transaction-id
    {
        campaign-id: uint,
        sender: principal,
        amount: uint,
        transaction-type: uint,
        category: (optional uint),
        description: (string-ascii 200),
        timestamp: uint,
        block-height: uint
    }
)

;; Map to track donations by donor and campaign
(define-map donor-contributions
    { donor: principal, campaign-id: uint }
    {
        total-donated: uint,
        donation-count: uint,
        first-donation: uint,
        last-donation: uint
    }
)

;; Map to track campaign expenses by category
(define-map campaign-expenses
    { campaign-id: uint, category: uint }
    {
        total-spent: uint,
        transaction-count: uint,
        largest-expense: uint
    }
)

;; Map to store campaign financial summaries
(define-map campaign-financials
    uint ;; campaign-id
    {
        total-raised: uint,
        total-spent: uint,
        net-balance: uint,
        donor-count: uint,
        expense-count: uint,
        last-activity: uint
    }
)

;; List to track all transactions for a campaign (limited implementation)
(define-map campaign-transactions
    uint ;; campaign-id
    (list 1000 uint) ;; List of transaction IDs
)

;; Map to track monthly financial reports
(define-map monthly-reports
    { campaign-id: uint, month: uint }
    {
        donations-received: uint,
        expenses-made: uint,
        net-change: uint,
        transaction-count: uint
    }
)

;; Private function to validate donation amount
(define-private (validate-donation-amount (amount uint))
    (and
        (>= amount MIN_DONATION_AMOUNT)
        (<= amount MAX_INDIVIDUAL_DONATION)
    )
)

;; Private function to validate expense category
(define-private (validate-expense-category (category uint))
    (and
        (>= category CATEGORY_ADVERTISING)
        (<= category CATEGORY_OTHER)
    )
)

;; Private function to check if caller is admin
(define-private (is-admin (caller principal))
    (is-eq caller (var-get contract-admin))
)

;; Private function to get current month (simplified)
(define-private (get-current-month)
    (/ stacks-block-height u4320) ;; Approximate blocks per month
)

;; Private function to update campaign financials
(define-private (update-campaign-financials (campaign-id uint) (amount uint) (is-donation bool))
    (let
        (
            (current-financials (default-to 
                {
                    total-raised: u0,
                    total-spent: u0,
                    net-balance: u0,
                    donor-count: u0,
                    expense-count: u0,
                    last-activity: u0
                }
                (map-get? campaign-financials campaign-id)
            ))
        )
        (if is-donation
            (map-set campaign-financials campaign-id
                (merge current-financials {
                    total-raised: (+ (get total-raised current-financials) amount),
                    net-balance: (+ (get net-balance current-financials) amount),
                    donor-count: (+ (get donor-count current-financials) u1),
                    last-activity: stacks-block-height
                })
            )
            (map-set campaign-financials campaign-id
                (merge current-financials {
                    total-spent: (+ (get total-spent current-financials) amount),
                    net-balance: (- (get net-balance current-financials) amount),
                    expense-count: (+ (get expense-count current-financials) u1),
                    last-activity: stacks-block-height
                })
            )
        )
    )
)

;; Private function to add transaction to campaign list
(define-private (add-transaction-to-campaign (campaign-id uint) (transaction-id uint))
    (let
        (
            (current-list (default-to (list) (map-get? campaign-transactions campaign-id)))
        )
        (map-set campaign-transactions campaign-id
            (unwrap! (as-max-len? (append current-list transaction-id) u1000) false)
        )
    )
)

;; Public function to make a donation to a campaign
(define-public (donate-to-campaign (campaign-id uint) (amount uint) (message (string-ascii 200)))
    (let
        (
            (caller tx-sender)
            (new-transaction-id (+ (var-get transaction-counter) u1))
        )
        ;; Validate donation amount
        (asserts! (validate-donation-amount amount) ERR_INVALID_AMOUNT)
        
        ;; Check campaign exists and is active (would call campaign-manager contract)
        ;; For this implementation, we'll assume campaign is valid
        
        ;; Transfer STX to contract (simplified - in real implementation would use STX transfer)
        ;; (try! (stx-transfer? amount caller (as-contract tx-sender)))
        
        ;; Record the transaction
        (map-set transactions new-transaction-id {
            campaign-id: campaign-id,
            sender: caller,
            amount: amount,
            transaction-type: TYPE_DONATION,
            category: none,
            description: message,
            timestamp: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))),
            block-height: stacks-block-height
        })
        
        ;; Update donor contributions
        (let
            (
                (donor-key { donor: caller, campaign-id: campaign-id })
                (current-contributions (default-to 
                    {
                        total-donated: u0,
                        donation-count: u0,
                        first-donation: stacks-block-height,
                        last-donation: stacks-block-height
                    }
                    (map-get? donor-contributions donor-key)
                ))
            )
            (map-set donor-contributions donor-key
                (merge current-contributions {
                    total-donated: (+ (get total-donated current-contributions) amount),
                    donation-count: (+ (get donation-count current-contributions) u1),
                    last-donation: stacks-block-height
                })
            )
        )
        
        ;; Update campaign financials
        (update-campaign-financials campaign-id amount true)
        
        ;; Add transaction to campaign list
        (add-transaction-to-campaign campaign-id new-transaction-id)
        
        ;; Update global statistics
        (var-set total-donations (+ (var-get total-donations) amount))
        (var-set transaction-counter new-transaction-id)
        
        (ok new-transaction-id)
    )
)

;; Public function to record campaign expense
(define-public (record-expense (campaign-id uint) (amount uint) (category uint) (description (string-ascii 200)))
    (let
        (
            (caller tx-sender)
            (new-transaction-id (+ (var-get transaction-counter) u1))
        )
        ;; Validate expense category
        (asserts! (validate-expense-category category) ERR_INVALID_CATEGORY)
        
        ;; Validate amount
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        
        ;; Check authorization (candidate or admin)
        ;; In real implementation, would verify against campaign-manager contract
        
        ;; Record the transaction
        (map-set transactions new-transaction-id {
            campaign-id: campaign-id,
            sender: caller,
            amount: amount,
            transaction-type: TYPE_EXPENSE,
            category: (some category),
            description: description,
            timestamp: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))),
            block-height: stacks-block-height
        })
        
        ;; Update campaign expenses by category
        (let
            (
                (expense-key { campaign-id: campaign-id, category: category })
                (current-expenses (default-to 
                    {
                        total-spent: u0,
                        transaction-count: u0,
                        largest-expense: u0
                    }
                    (map-get? campaign-expenses expense-key)
                ))
            )
            (map-set campaign-expenses expense-key
                (merge current-expenses {
                    total-spent: (+ (get total-spent current-expenses) amount),
                    transaction-count: (+ (get transaction-count current-expenses) u1),
                    largest-expense: (if (> amount (get largest-expense current-expenses)) amount (get largest-expense current-expenses))
                })
            )
        )
        
        ;; Update campaign financials
        (update-campaign-financials campaign-id amount false)
        
        ;; Add transaction to campaign list
        (add-transaction-to-campaign campaign-id new-transaction-id)
        
        ;; Update global statistics
        (var-set total-expenses (+ (var-get total-expenses) amount))
        (var-set transaction-counter new-transaction-id)
        
        (ok new-transaction-id)
    )
)

;; Public function to generate monthly report
(define-public (generate-monthly-report (campaign-id uint))
    (let
        (
            (current-month (get-current-month))
            (report-key { campaign-id: campaign-id, month: current-month })
            (financials (unwrap! (map-get? campaign-financials campaign-id) ERR_CAMPAIGN_NOT_FOUND))
        )
        ;; Generate and store monthly report
        (map-set monthly-reports report-key {
            donations-received: (get total-raised financials),
            expenses-made: (get total-spent financials),
            net-change: (get net-balance financials),
            transaction-count: (+ (get donor-count financials) (get expense-count financials))
        })
        
        (ok true)
    )
)

;; Read-only function to get transaction details
(define-read-only (get-transaction (transaction-id uint))
    (map-get? transactions transaction-id)
)

;; Read-only function to get donor contributions
(define-read-only (get-donor-contributions (donor principal) (campaign-id uint))
    (map-get? donor-contributions { donor: donor, campaign-id: campaign-id })
)

;; Read-only function to get campaign expenses by category
(define-read-only (get-campaign-expenses-by-category (campaign-id uint) (category uint))
    (map-get? campaign-expenses { campaign-id: campaign-id, category: category })
)

;; Read-only function to get campaign financial summary
(define-read-only (get-campaign-financials (campaign-id uint))
    (map-get? campaign-financials campaign-id)
)

;; Read-only function to get campaign transactions
(define-read-only (get-campaign-transactions (campaign-id uint))
    (map-get? campaign-transactions campaign-id)
)

;; Read-only function to get monthly report
(define-read-only (get-monthly-report (campaign-id uint) (month uint))
    (map-get? monthly-reports { campaign-id: campaign-id, month: month })
)

;; Read-only function to get global statistics
(define-read-only (get-global-stats)
    {
        total-donations: (var-get total-donations),
        total-expenses: (var-get total-expenses),
        total-campaigns: (var-get total-campaigns),
        total-transactions: (var-get transaction-counter)
    }
)

;; Read-only function to get contract admin
(define-read-only (get-admin)
    (var-get contract-admin)
)

;; Read-only function to validate transaction type
(define-read-only (get-transaction-type-name (transaction-type uint))
    (if (is-eq transaction-type TYPE_DONATION)
        "Donation"
        (if (is-eq transaction-type TYPE_EXPENSE)
            "Expense"
            (if (is-eq transaction-type TYPE_REFUND)
                "Refund"
                "Unknown"
            )
        )
    )
)

;; Read-only function to get category name
(define-read-only (get-category-name (category uint))
    (if (is-eq category CATEGORY_ADVERTISING)
        "Advertising"
        (if (is-eq category CATEGORY_EVENTS)
            "Events"
            (if (is-eq category CATEGORY_STAFF)
                "Staff"
                (if (is-eq category CATEGORY_MATERIALS)
                    "Materials"
                    (if (is-eq category CATEGORY_TRAVEL)
                        "Travel"
                        "Other"
                    )
                )
            )
        )
    )
)
