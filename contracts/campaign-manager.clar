;; Campaign Manager Smart Contract
;; Manages electoral campaign registration, validation, and lifecycle

;; Constants for campaign status and error codes
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_CAMPAIGN_EXISTS (err u402))
(define-constant ERR_CAMPAIGN_NOT_FOUND (err u403))
(define-constant ERR_INVALID_PARAMS (err u404))
(define-constant ERR_CAMPAIGN_CLOSED (err u405))
(define-constant ERR_CAMPAIGN_ACTIVE (err u406))

;; Campaign status constants
(define-constant STATUS_PENDING u0)
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_CLOSED u2)
(define-constant STATUS_SUSPENDED u3)

;; Maximum values for validation
(define-constant MAX_CAMPAIGN_NAME_LENGTH u100)
(define-constant MAX_DESCRIPTION_LENGTH u500)
(define-constant MIN_CAMPAIGN_DURATION u30) ;; 30 blocks minimum
(define-constant MAX_CAMPAIGN_DURATION u52560) ;; ~1 year in blocks

;; Contract deployer (admin)
(define-data-var contract-admin principal tx-sender)

;; Campaign counter for unique IDs
(define-data-var campaign-counter uint u0)

;; Data structure for campaign information
(define-map campaigns
    uint ;; campaign-id
    {
        candidate: principal,
        campaign-name: (string-ascii 100),
        description: (string-ascii 500),
        start-block: uint,
        end-block: uint,
        status: uint,
        total-raised: uint,
        total-spent: uint,
        created-at: uint
    }
)

;; Map to track if a principal has an active campaign
(define-map candidate-campaigns principal uint)

;; Map to store campaign compliance data
(define-map campaign-compliance
    uint ;; campaign-id
    {
        is-compliant: bool,
        last-audit: uint,
        violations: uint,
        notes: (string-ascii 200)
    }
)

;; Campaign statistics
(define-map campaign-stats
    uint ;; campaign-id
    {
        donor-count: uint,
        transaction-count: uint,
        largest-donation: uint,
        average-donation: uint
    }
)

;; Private function to validate campaign parameters
(define-private (validate-campaign-params (name (string-ascii 100)) (description (string-ascii 500)) (duration uint))
    (and
        (> (len name) u0)
        (<= (len name) MAX_CAMPAIGN_NAME_LENGTH)
        (> (len description) u0)
        (<= (len description) MAX_DESCRIPTION_LENGTH)
        (>= duration MIN_CAMPAIGN_DURATION)
        (<= duration MAX_CAMPAIGN_DURATION)
    )
)

;; Private function to check if caller is admin
(define-private (is-admin (caller principal))
    (is-eq caller (var-get contract-admin))
)

;; Private function to check if campaign exists
(define-private (campaign-exists (campaign-id uint))
    (is-some (map-get? campaigns campaign-id))
)

;; Private function to get campaign status
(define-private (get-campaign-status (campaign-id uint))
    (match (map-get? campaigns campaign-id)
        campaign (get status campaign)
        u999 ;; Invalid status if not found
    )
)

;; Private function to update campaign totals
(define-private (update-campaign-totals (campaign-id uint) (amount uint) (is-donation bool))
    (match (map-get? campaigns campaign-id)
        campaign
        (let
            (
                (new-raised (if is-donation (+ (get total-raised campaign) amount) (get total-raised campaign)))
                (new-spent (if (not is-donation) (+ (get total-spent campaign) amount) (get total-spent campaign)))
            )
            (map-set campaigns campaign-id
                (merge campaign {
                    total-raised: new-raised,
                    total-spent: new-spent
                })
            )
        )
        false
    )
)

;; Public function to register a new campaign
(define-public (register-campaign 
    (campaign-name (string-ascii 100)) 
    (description (string-ascii 500)) 
    (duration uint)
)
    (let
        (
            (caller tx-sender)
            (new-id (+ (var-get campaign-counter) u1))
            (start-block stacks-block-height)
            (end-block (+ stacks-block-height duration))
        )
        ;; Validate parameters
        (asserts! (validate-campaign-params campaign-name description duration) ERR_INVALID_PARAMS)
        
        ;; Check if candidate already has an active campaign
        (asserts! (is-none (map-get? candidate-campaigns caller)) ERR_CAMPAIGN_EXISTS)
        
        ;; Create new campaign
        (map-set campaigns new-id {
            candidate: caller,
            campaign-name: campaign-name,
            description: description,
            start-block: start-block,
            end-block: end-block,
            status: STATUS_PENDING,
            total-raised: u0,
            total-spent: u0,
            created-at: stacks-block-height
        })
        
        ;; Set candidate-campaign mapping
        (map-set candidate-campaigns caller new-id)
        
        ;; Initialize compliance data
        (map-set campaign-compliance new-id {
            is-compliant: true,
            last-audit: stacks-block-height,
            violations: u0,
            notes: "Campaign registered"
        })
        
        ;; Initialize statistics
        (map-set campaign-stats new-id {
            donor-count: u0,
            transaction-count: u0,
            largest-donation: u0,
            average-donation: u0
        })
        
        ;; Update counter
        (var-set campaign-counter new-id)
        
        (ok new-id)
    )
)

;; Public function to activate a campaign (admin only)
(define-public (activate-campaign (campaign-id uint))
    (begin
        ;; Check admin authorization
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        
        ;; Check if campaign exists
        (asserts! (campaign-exists campaign-id) ERR_CAMPAIGN_NOT_FOUND)
        
        ;; Check if campaign is in pending status
        (asserts! (is-eq (get-campaign-status campaign-id) STATUS_PENDING) ERR_INVALID_PARAMS)
        
        ;; Update campaign status
        (match (map-get? campaigns campaign-id)
            campaign
            (begin
                (map-set campaigns campaign-id
                    (merge campaign { status: STATUS_ACTIVE })
                )
                (ok true)
            )
            ERR_CAMPAIGN_NOT_FOUND
        )
    )
)

;; Public function to close a campaign
(define-public (close-campaign (campaign-id uint))
    (let
        (
            (caller tx-sender)
        )
        ;; Check if campaign exists
        (asserts! (campaign-exists campaign-id) ERR_CAMPAIGN_NOT_FOUND)
        
        (match (map-get? campaigns campaign-id)
            campaign
            (begin
                ;; Check authorization (candidate or admin)
                (asserts! (or (is-eq caller (get candidate campaign)) (is-admin caller)) ERR_UNAUTHORIZED)
                
                ;; Check if campaign is active
                (asserts! (is-eq (get status campaign) STATUS_ACTIVE) ERR_CAMPAIGN_CLOSED)
                
                ;; Update campaign status
                (map-set campaigns campaign-id
                    (merge campaign { status: STATUS_CLOSED })
                )
                
                ;; Remove candidate-campaign mapping
                (map-delete candidate-campaigns (get candidate campaign))
                
                (ok true)
            )
            ERR_CAMPAIGN_NOT_FOUND
        )
    )
)

;; Public function to update campaign totals (called by funding-tracker)
(define-public (update-totals (campaign-id uint) (amount uint) (is-donation bool))
    ;; This should only be called by the funding-tracker contract
    ;; In a real implementation, you would restrict this to the funding-tracker contract address
    (begin
        (asserts! (campaign-exists campaign-id) ERR_CAMPAIGN_NOT_FOUND)
        (asserts! (is-eq (get-campaign-status campaign-id) STATUS_ACTIVE) ERR_CAMPAIGN_CLOSED)
        (ok (update-campaign-totals campaign-id amount is-donation))
    )
)

;; Read-only function to get campaign details
(define-read-only (get-campaign (campaign-id uint))
    (map-get? campaigns campaign-id)
)

;; Read-only function to get campaign by candidate
(define-read-only (get-campaign-by-candidate (candidate principal))
    (match (map-get? candidate-campaigns candidate)
        campaign-id (map-get? campaigns campaign-id)
        none
    )
)

;; Read-only function to get campaign compliance
(define-read-only (get-campaign-compliance (campaign-id uint))
    (map-get? campaign-compliance campaign-id)
)

;; Read-only function to get campaign statistics
(define-read-only (get-campaign-stats (campaign-id uint))
    (map-get? campaign-stats campaign-id)
)

;; Read-only function to get total campaigns
(define-read-only (get-total-campaigns)
    (var-get campaign-counter)
)

;; Read-only function to check if campaign is active
(define-read-only (is-campaign-active (campaign-id uint))
    (is-eq (get-campaign-status campaign-id) STATUS_ACTIVE)
)

;; Read-only function to get contract admin
(define-read-only (get-admin)
    (var-get contract-admin)
)
