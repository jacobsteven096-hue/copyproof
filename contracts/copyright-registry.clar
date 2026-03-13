;; CopyProof - Decentralized Copyright Protection System
;; A comprehensive smart contract for on-chain creative ownership protection

;; Constants for error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALREADY-EXISTS (err u101))
(define-constant ERR-NOT-FOUND (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-TRANSFER-TO-SELF (err u104))
(define-constant ERR-INVALID-HASH (err u105))
(define-constant ERR-INVALID-CONTENT-TYPE (err u106))
(define-constant ERR-TITLE-TOO-LONG (err u107))
(define-constant ERR-DESCRIPTION-TOO-LONG (err u108))

;; Constants for validation
(define-constant MAX-TITLE-LENGTH u100)
(define-constant MAX-DESCRIPTION-LENGTH u500)
(define-constant MIN-HASH-LENGTH u32)

;; Contract owner for administrative functions
(define-constant CONTRACT-OWNER tx-sender)

;; Data structures

;; Copyright record containing all registration information
(define-map copyrights
  { content-hash: (buff 32) }
  {
    owner: principal,
    title: (string-utf8 100),
    description: (string-utf8 500),
    content-type: (string-ascii 20),
    registration-height: uint,
    registration-timestamp: uint,
    is-active: bool
  }
)

;; Transfer history for audit trail
(define-map transfer-history
  { content-hash: (buff 32), transfer-id: uint }
  {
    from-owner: principal,
    to-owner: principal,
    transfer-height: uint,
    transfer-timestamp: uint
  }
)

;; Content hash to transfer counter mapping
(define-map transfer-counters
  { content-hash: (buff 32) }
  { count: uint }
)

;; Owner to content mapping for reverse lookups
(define-map owner-content
  { owner: principal, content-hash: (buff 32) }
  { registered: bool }
)

;; Global statistics
(define-data-var total-registrations uint u0)
(define-data-var total-transfers uint u0)

;; Private helper functions

;; Validate content hash format
(define-private (is-valid-hash (hash (buff 32)))
  (is-eq (len hash) MIN-HASH-LENGTH)
)

;; Validate content type
(define-private (is-valid-content-type (content-type (string-ascii 20)))
  (or 
    (is-eq content-type "text")
    (is-eq content-type "image")
    (is-eq content-type "audio")
    (is-eq content-type "video")
    (is-eq content-type "document")
    (is-eq content-type "software")
    (is-eq content-type "other")
  )
)

;; Validate title length
(define-private (is-valid-title (title (string-utf8 100)))
  (and 
    (> (len title) u0)
    (<= (len title) MAX-TITLE-LENGTH)
  )
)

;; Validate description length
(define-private (is-valid-description (description (string-utf8 500)))
  (<= (len description) MAX-DESCRIPTION-LENGTH)
)

;; Get current timestamp (using block height as proxy)
(define-private (get-current-timestamp)
  stacks-block-height
)

;; Increment transfer counter
(define-private (increment-transfer-counter (content-hash (buff 32)))
  (let 
    (
      (current-count (default-to u0 (get count (map-get? transfer-counters { content-hash: content-hash }))))
      (new-count (+ current-count u1))
    )
    (map-set transfer-counters { content-hash: content-hash } { count: new-count })
    new-count
  )
)

;; Public functions

;; Register a new copyright
(define-public (register-copyright 
  (content-hash (buff 32))
  (title (string-utf8 100))
  (description (string-utf8 500))
  (content-type (string-ascii 20))
  )
  (let 
    (
      (existing-copyright (map-get? copyrights { content-hash: content-hash }))
      (current-height stacks-block-height)
      (current-timestamp (get-current-timestamp))
    )
    ;; Validation checks
    (asserts! (is-valid-hash content-hash) ERR-INVALID-HASH)
    (asserts! (is-valid-title title) ERR-TITLE-TOO-LONG)
    (asserts! (is-valid-description description) ERR-DESCRIPTION-TOO-LONG)
    (asserts! (is-valid-content-type content-type) ERR-INVALID-CONTENT-TYPE)
    (asserts! (is-none existing-copyright) ERR-ALREADY-EXISTS)
    
    ;; Register the copyright
    (map-set copyrights 
      { content-hash: content-hash }
      {
        owner: tx-sender,
        title: title,
        description: description,
        content-type: content-type,
        registration-height: current-height,
        registration-timestamp: current-timestamp,
        is-active: true
      }
    )
    
    ;; Add to owner-content mapping
    (map-set owner-content
      { owner: tx-sender, content-hash: content-hash }
      { registered: true }
    )
    
    ;; Initialize transfer counter
    (map-set transfer-counters
      { content-hash: content-hash }
      { count: u0 }
    )
    
    ;; Update statistics
    (var-set total-registrations (+ (var-get total-registrations) u1))
    
    (ok { 
      content-hash: content-hash,
      owner: tx-sender,
      registration-height: current-height,
      registration-timestamp: current-timestamp
    })
  )
)

;; Transfer copyright ownership
(define-public (transfer-copyright 
  (content-hash (buff 32))
  (new-owner principal)
  )
  (let 
    (
      (copyright-data (unwrap! (map-get? copyrights { content-hash: content-hash }) ERR-NOT-FOUND))
      (current-owner (get owner copyright-data))
      (current-height stacks-block-height)
      (current-timestamp (get-current-timestamp))
      (transfer-count (increment-transfer-counter content-hash))
    )
    ;; Validation checks
    (asserts! (is-eq tx-sender current-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq tx-sender new-owner)) ERR-TRANSFER-TO-SELF)
    (asserts! (get is-active copyright-data) ERR-NOT-FOUND)
    
    ;; Update copyright record with new owner
    (map-set copyrights
      { content-hash: content-hash }
      (merge copyright-data { owner: new-owner })
    )
    
    ;; Remove from old owner mapping
    (map-delete owner-content
      { owner: current-owner, content-hash: content-hash }
    )
    
    ;; Add to new owner mapping
    (map-set owner-content
      { owner: new-owner, content-hash: content-hash }
      { registered: true }
    )
    
    ;; Record transfer in history
    (map-set transfer-history
      { content-hash: content-hash, transfer-id: transfer-count }
      {
        from-owner: current-owner,
        to-owner: new-owner,
        transfer-height: current-height,
        transfer-timestamp: current-timestamp
      }
    )
    
    ;; Update statistics
    (var-set total-transfers (+ (var-get total-transfers) u1))
    
    (ok {
      content-hash: content-hash,
      from-owner: current-owner,
      to-owner: new-owner,
      transfer-height: current-height,
      transfer-id: transfer-count
    })
  )
)

;; Update copyright metadata (only by owner)
(define-public (update-copyright-metadata
  (content-hash (buff 32))
  (new-title (string-utf8 100))
  (new-description (string-utf8 500))
  )
  (let 
    (
      (copyright-data (unwrap! (map-get? copyrights { content-hash: content-hash }) ERR-NOT-FOUND))
      (current-owner (get owner copyright-data))
    )
    ;; Validation checks
    (asserts! (is-eq tx-sender current-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-title new-title) ERR-TITLE-TOO-LONG)
    (asserts! (is-valid-description new-description) ERR-DESCRIPTION-TOO-LONG)
    (asserts! (get is-active copyright-data) ERR-NOT-FOUND)
    
    ;; Update metadata
    (map-set copyrights
      { content-hash: content-hash }
      (merge copyright-data { 
        title: new-title,
        description: new-description
      })
    )
    
    (ok {
      content-hash: content-hash,
      title: new-title,
      description: new-description,
      updated-by: tx-sender
    })
  )
)

;; Deactivate copyright (only by owner - for DMCA compliance)
(define-public (deactivate-copyright (content-hash (buff 32)))
  (let 
    (
      (copyright-data (unwrap! (map-get? copyrights { content-hash: content-hash }) ERR-NOT-FOUND))
      (current-owner (get owner copyright-data))
    )
    ;; Validation checks
    (asserts! (is-eq tx-sender current-owner) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active copyright-data) ERR-NOT-FOUND)
    
    ;; Deactivate copyright
    (map-set copyrights
      { content-hash: content-hash }
      (merge copyright-data { is-active: false })
    )
    
    (ok {
      content-hash: content-hash,
      deactivated-by: tx-sender,
      deactivated-at: stacks-block-height
    })
  )
)

;; Read-only functions

;; Get copyright information
(define-read-only (get-copyright (content-hash (buff 32)))
  (map-get? copyrights { content-hash: content-hash })
)

;; Verify ownership
(define-read-only (verify-ownership (content-hash (buff 32)) (claimed-owner principal))
  (match (map-get? copyrights { content-hash: content-hash })
    copyright-data
    {
      is-valid: true,
      is-owner: (is-eq (get owner copyright-data) claimed-owner),
      actual-owner: (some (get owner copyright-data)),
      is-active: (get is-active copyright-data)
    }
    {
      is-valid: false,
      is-owner: false,
      actual-owner: none,
      is-active: false
    }
  )
)

;; Check if content is registered
(define-read-only (is-registered (content-hash (buff 32)))
  (is-some (map-get? copyrights { content-hash: content-hash }))
)

;; Get transfer history
(define-read-only (get-transfer-history (content-hash (buff 32)) (transfer-id uint))
  (map-get? transfer-history { content-hash: content-hash, transfer-id: transfer-id })
)

;; Get transfer count
(define-read-only (get-transfer-count (content-hash (buff 32)))
  (default-to u0 (get count (map-get? transfer-counters { content-hash: content-hash })))
)

;; Check if user owns content
(define-read-only (user-owns-content (owner principal) (content-hash (buff 32)))
  (is-some (map-get? owner-content { owner: owner, content-hash: content-hash }))
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-registrations: (var-get total-registrations),
    total-transfers: (var-get total-transfers),
    contract-owner: CONTRACT-OWNER
  }
)

;; Get current block info
(define-read-only (get-block-info)
  {
    current-height: stacks-block-height,
    current-timestamp: (get-current-timestamp)
  }
)

;; Batch verification function
(define-read-only (batch-verify-ownership (content-hashes (list 10 (buff 32))) (claimed-owner principal))
  (map verify-single-ownership content-hashes)
)

;; Helper function for batch verification
(define-private (verify-single-ownership (content-hash (buff 32)))
  (let 
    (
      (verification-result (verify-ownership content-hash tx-sender))
    )
    {
      content-hash: content-hash,
      is-valid: (get is-valid verification-result),
      is-owner: (get is-owner verification-result),
      is-active: (get is-active verification-result)
    }
  )
)

