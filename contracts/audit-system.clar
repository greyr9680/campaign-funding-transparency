;; Campaign Funding Audit System
;; Independent smart contract for comprehensive audit trail management
;; Built for transparency and regulatory compliance

;; Error constants
(define-constant ERR_UNAUTHORIZED u100)
(define-constant ERR_INVALID_AUDIT_ID u101)
(define-constant ERR_AUDIT_ALREADY_EXISTS u102)
(define-constant ERR_INVALID_STATUS u103)
(define-constant ERR_INVALID_AMOUNT u104)
(define-constant ERR_INVALID_TIMESTAMP u105)
(define-constant ERR_AUDIT_NOT_FOUND u106)
(define-constant ERR_AUDIT_SEALED u107)
(define-constant ERR_INVALID_REVIEWER u108)
(define-constant ERR_CONTRACT_PAUSED u109)

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Circuit breaker state
(define-data-var contract-paused bool false)

;; Audit status enumeration
(define-constant AUDIT_STATUS_PENDING u0)
(define-constant AUDIT_STATUS_REVIEWED u1)
(define-constant AUDIT_STATUS_SEALED u2)
(define-constant AUDIT_STATUS_FLAGGED u3)

;; Data structures
(define-map audit-records
  { audit-id: uint }
  {
    campaign-id: (string-ascii 64),
    transaction-type: (string-ascii 32),
    amount: uint,
    timestamp: uint,
    description: (string-ascii 256),
    status: uint,
    reviewer: (optional principal),
    review-timestamp: (optional uint),
    review-notes: (optional (string-ascii 512)),
    created-by: principal,
    block-height: uint
  }
)

(define-map audit-metadata
  { audit-id: uint }
  {
    total-audits: uint,
    flagged-count: uint,
    sealed-count: uint,
    last-review: (optional uint)
  }
)

(define-map campaign-audit-summary
  { campaign-id: (string-ascii 64) }
  {
    total-transactions: uint,
    total-amount: uint,
    pending-audits: uint,
    flagged-audits: uint,
    last-audit: (optional uint)
  }
)

;; Global audit counter
(define-data-var audit-counter uint u0)

;; Authorized reviewers
(define-map authorized-reviewers
  { reviewer: principal }
  { active: bool, added-at: uint }
)

;; Public functions

;; Create new audit record
(define-public (create-audit-record 
  (campaign-id (string-ascii 64))
  (transaction-type (string-ascii 32))
  (amount uint)
  (description (string-ascii 256)))
  (let 
    ((audit-id (+ (var-get audit-counter) u1))
     (current-height block-height)
     (current-time (unwrap! (get-block-info? time current-height) (err ERR_INVALID_TIMESTAMP))))
    
    (asserts! (not (var-get contract-paused)) (err ERR_CONTRACT_PAUSED))
    
    ;; Validate inputs
    (asserts! (> amount u0) (err ERR_INVALID_AMOUNT))
    (asserts! (> (len campaign-id) u0) (err ERR_INVALID_AUDIT_ID))
    
    ;; Create audit record
    (map-set audit-records
      { audit-id: audit-id }
      {
        campaign-id: campaign-id,
        transaction-type: transaction-type,
        amount: amount,
        timestamp: current-time,
        description: description,
        status: AUDIT_STATUS_PENDING,
        reviewer: none,
        review-timestamp: none,
        review-notes: none,
        created-by: tx-sender,
        block-height: current-height
      }
    )
    
    ;; Update audit counter
    (var-set audit-counter audit-id)
    
    ;; Update campaign summary
    (update-campaign-summary campaign-id amount audit-id)
    
    (ok audit-id)
  )
)

;; Review audit record (only authorized reviewers)
(define-public (review-audit-record
  (audit-id uint)
  (new-status uint)
  (review-notes (string-ascii 512)))
  (let 
    ((audit-record (unwrap! (map-get? audit-records { audit-id: audit-id }) (err ERR_AUDIT_NOT_FOUND)))
     (current-height block-height)
     (current-time (unwrap! (get-block-info? time current-height) (err ERR_INVALID_TIMESTAMP))))
    
    (asserts! (not (var-get contract-paused)) (err ERR_CONTRACT_PAUSED))
    
    ;; Check if reviewer is authorized
    (asserts! (is-authorized-reviewer tx-sender) (err ERR_UNAUTHORIZED))
    
    ;; Validate status
    (asserts! (or (is-eq new-status AUDIT_STATUS_REVIEWED)
                  (is-eq new-status AUDIT_STATUS_SEALED)
                  (is-eq new-status AUDIT_STATUS_FLAGGED)) (err ERR_INVALID_STATUS))
    
    ;; Check if audit is not already sealed
    (asserts! (not (is-eq (get status audit-record) AUDIT_STATUS_SEALED)) (err ERR_AUDIT_SEALED))
    
    ;; Update audit record
    (map-set audit-records
      { audit-id: audit-id }
      (merge audit-record {
        status: new-status,
        reviewer: (some tx-sender),
        review-timestamp: (some current-time),
        review-notes: (some review-notes)
      })
    )
    
    ;; Update campaign summary if flagged
    (if (is-eq new-status AUDIT_STATUS_FLAGGED)
      (update-campaign-flagged-count (get campaign-id audit-record))
      true
    )
    
    (ok true)
  )
)

;; Add authorized reviewer (only contract owner)
(define-public (add-authorized-reviewer (reviewer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_UNAUTHORIZED))
    (map-set authorized-reviewers
      { reviewer: reviewer }
      { active: true, added-at: block-height }
    )
    (ok true)
  )
)

;; Remove authorized reviewer (only contract owner)
(define-public (remove-authorized-reviewer (reviewer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_UNAUTHORIZED))
    (map-delete authorized-reviewers { reviewer: reviewer })
    (ok true)
  )
)

;; Pause contract operations (only contract owner)
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_UNAUTHORIZED))
    (asserts! (not (var-get contract-paused)) (err ERR_INVALID_STATUS))
    (var-set contract-paused true)
    (ok true)
  )
)

;; Resume contract operations (only contract owner)
(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_UNAUTHORIZED))
    (asserts! (var-get contract-paused) (err ERR_INVALID_STATUS))
    (var-set contract-paused false)
    (ok true)
  )
)

;; Seal audit record (final status, cannot be changed)
(define-public (seal-audit-record (audit-id uint))
  (let 
    ((audit-record (unwrap! (map-get? audit-records { audit-id: audit-id }) (err ERR_AUDIT_NOT_FOUND))))
    
    (asserts! (not (var-get contract-paused)) (err ERR_CONTRACT_PAUSED))
    
    ;; Check if reviewer is authorized
    (asserts! (is-authorized-reviewer tx-sender) (err ERR_UNAUTHORIZED))
    
    ;; Check if audit is reviewed
    (asserts! (is-eq (get status audit-record) AUDIT_STATUS_REVIEWED) (err ERR_INVALID_STATUS))
    
    ;; Seal the audit
    (map-set audit-records
      { audit-id: audit-id }
      (merge audit-record { status: AUDIT_STATUS_SEALED })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get audit record by ID
(define-read-only (get-audit-record (audit-id uint))
  (map-get? audit-records { audit-id: audit-id })
)

;; Get campaign audit summary
(define-read-only (get-campaign-summary (campaign-id (string-ascii 64)))
  (map-get? campaign-audit-summary { campaign-id: campaign-id })
)

;; Check if reviewer is authorized
(define-read-only (is-authorized-reviewer (reviewer principal))
  (match (map-get? authorized-reviewers { reviewer: reviewer })
    reviewer-data (get active reviewer-data)
    false
  )
)

;; Get total audit count
(define-read-only (get-total-audits)
  (var-get audit-counter)
)

;; Get audit records by status
(define-read-only (get-audits-by-status (status uint))
  (if (or (is-eq status AUDIT_STATUS_PENDING)
          (is-eq status AUDIT_STATUS_REVIEWED)
          (is-eq status AUDIT_STATUS_SEALED)
          (is-eq status AUDIT_STATUS_FLAGGED))
    (some status)
    none
  )
)

;; Check if audit exists
(define-read-only (audit-exists (audit-id uint))
  (is-some (map-get? audit-records { audit-id: audit-id }))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  CONTRACT_OWNER
)

;; Get contract pause status
(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Private functions

;; Update campaign summary statistics
(define-private (update-campaign-summary 
  (campaign-id (string-ascii 64))
  (amount uint)
  (audit-id uint))
  (let 
    ((existing-summary (default-to 
                        { total-transactions: u0, total-amount: u0, pending-audits: u0, flagged-audits: u0, last-audit: none }
                        (map-get? campaign-audit-summary { campaign-id: campaign-id }))))
    
    (map-set campaign-audit-summary
      { campaign-id: campaign-id }
      {
        total-transactions: (+ (get total-transactions existing-summary) u1),
        total-amount: (+ (get total-amount existing-summary) amount),
        pending-audits: (+ (get pending-audits existing-summary) u1),
        flagged-audits: (get flagged-audits existing-summary),
        last-audit: (some audit-id)
      }
    )
  )
)

;; Update flagged count for campaign
(define-private (update-campaign-flagged-count (campaign-id (string-ascii 64)))
  (let 
    ((existing-summary (default-to 
                        { total-transactions: u0, total-amount: u0, pending-audits: u0, flagged-audits: u0, last-audit: none }
                        (map-get? campaign-audit-summary { campaign-id: campaign-id }))))
    
    (map-set campaign-audit-summary
      { campaign-id: campaign-id }
      (merge existing-summary {
        flagged-audits: (+ (get flagged-audits existing-summary) u1),
        pending-audits: (if (> (get pending-audits existing-summary) u0)
                           (- (get pending-audits existing-summary) u1)
                           u0)
      })
    )
  )
)

;; Initialize contract (add contract owner as authorized reviewer)
(map-set authorized-reviewers
  { reviewer: CONTRACT_OWNER }
  { active: true, added-at: block-height }
)