;; SeaAudit - Oracle-verified on-chain records for seafood freshness and sustainable catch compliance
;; Enables real-time auditability of seafood supply chain data

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-INVALID-PARAMS        (err u103))
(define-constant ERR-ORACLE-NOT-REGISTERED (err u104))
(define-constant ERR-CATCH-EXPIRED        (err u105))
(define-constant ERR-BATCH-CLOSED         (err u106))
(define-constant ERR-INSUFFICIENT-ORACLES (err u107))
(define-constant ERR-ALREADY-ATTESTED     (err u108))
(define-constant ERR-QUOTA-EXCEEDED       (err u109))
(define-constant ERR-INVALID-STATUS       (err u110))

;; Freshness status codes
(define-constant FRESHNESS-EXCELLENT u1)
(define-constant FRESHNESS-GOOD      u2)
(define-constant FRESHNESS-FAIR      u3)
(define-constant FRESHNESS-POOR      u4)
(define-constant FRESHNESS-SPOILED   u5)

;; Compliance status codes
(define-constant COMPLIANCE-VERIFIED    u1)
(define-constant COMPLIANCE-PENDING     u2)
(define-constant COMPLIANCE-FLAGGED     u3)
(define-constant COMPLIANCE-REJECTED    u4)

;; Batch status
(define-constant BATCH-OPEN     u1)
(define-constant BATCH-CLOSED   u2)
(define-constant BATCH-DISPUTED u3)

;; Minimum oracle attestations required to finalize a batch
(define-constant MIN-ORACLE-ATTESTATIONS u2)

;; Max freshness window in blocks (~7 days at ~10 min/block)
(define-constant MAX-FRESHNESS-BLOCKS u1008)

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

;; Global counters
(define-data-var next-batch-id    uint u1)
(define-data-var next-catch-id    uint u1)
(define-data-var next-audit-id    uint u1)
(define-data-var total-batches    uint u0)
(define-data-var total-catches    uint u0)
(define-data-var total-audits     uint u0)

;; Registered oracles - trusted data providers
(define-map oracles
  { oracle: principal }
  {
    name:          (string-ascii 64),
    active:        bool,
    total-reports: uint,
    registered-at: uint
  }
)

;; Registered fishers / fishing vessels
(define-map fishers
  { fisher: principal }
  {
    name:           (string-ascii 64),
    vessel-id:      (string-ascii 32),
    license-number: (string-ascii 32),
    active:         bool,
    registered-at:  uint,
    total-catches:  uint
  }
)

;; Species quota registry - tracks allowable catch per species per season
(define-map species-quotas
  { species-code: (string-ascii 16), season-id: uint }
  {
    max-weight-kg:    uint,
    caught-weight-kg: uint,
    active:           bool,
    set-by:           principal,
    set-at:           uint
  }
)

;; Individual catch records
(define-map catches
  { catch-id: uint }
  {
    fisher:            principal,
    vessel-id:         (string-ascii 32),
    species-code:      (string-ascii 16),
    catch-weight-kg:   uint,
    catch-location:    (string-ascii 64),
    catch-timestamp:   uint,
    season-id:         uint,
    gear-type:         (string-ascii 32),
    freshness-status:  uint,
    compliance-status: uint,
    batch-id:          (optional uint),
    notes:             (string-ascii 128)
  }
)

;; Batch records - groups of catches submitted together
(define-map batches
  { batch-id: uint }
  {
    fisher:            principal,
    created-at:        uint,
    closed-at:         (optional uint),
    status:            uint,
    catch-count:       uint,
    total-weight-kg:   uint,
    freshness-status:  uint,
    compliance-status: uint,
    attestation-count: uint,
    dispute-reason:    (string-ascii 128)
  }
)

;; Track which catches belong to which batch
(define-map batch-catches
  { batch-id: uint, catch-id: uint }
  { included: bool }
)

;; Oracle attestations on batches
(define-map oracle-attestations
  { batch-id: uint, oracle: principal }
  {
    freshness-score:  uint,
    compliance-score: uint,
    attested-at:      uint,
    notes:            (string-ascii 128),
    passed:           bool
  }
)

;; Audit trail records - immutable log of compliance actions
(define-map audit-records
  { audit-id: uint }
  {
    batch-id:        uint,
    auditor:         principal,
    action:          (string-ascii 32),
    previous-status: uint,
    new-status:      uint,
    reason:          (string-ascii 128),
    block-height:    uint
  }
)

;; Lightweight catch count index per fisher
(define-map fisher-catch-count
  { fisher: principal }
  { count: uint }
)

;; Dispute records
(define-map disputes
  { batch-id: uint }
  {
    raised-by:   principal,
    raised-at:   uint,
    reason:      (string-ascii 128),
    resolved:    bool,
    resolved-at: (optional uint),
    resolution:  (string-ascii 128)
  }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-registered-oracle (who principal))
  (match (map-get? oracles { oracle: who })
    oracle-data (get active oracle-data)
    false
  )
)

(define-private (is-registered-fisher (who principal))
  (match (map-get? fishers { fisher: who })
    fisher-data (get active fisher-data)
    false
  )
)

(define-private (freshness-valid (status uint))
  (and (>= status FRESHNESS-EXCELLENT) (<= status FRESHNESS-SPOILED))
)

(define-private (compliance-valid (status uint))
  (and (>= status COMPLIANCE-VERIFIED) (<= status COMPLIANCE-REJECTED))
)

(define-private (get-next-batch-id)
  (let ((current (var-get next-batch-id)))
    (var-set next-batch-id (+ current u1))
    current
  )
)

(define-private (get-next-catch-id)
  (let ((current (var-get next-catch-id)))
    (var-set next-catch-id (+ current u1))
    current
  )
)

(define-private (get-next-audit-id)
  (let ((current (var-get next-audit-id)))
    (var-set next-audit-id (+ current u1))
    current
  )
)

(define-private (record-audit-entry
    (batch-id        uint)
    (action          (string-ascii 32))
    (previous-status uint)
    (new-status      uint)
    (reason          (string-ascii 128)))
  (let ((audit-id (get-next-audit-id)))
    (map-set audit-records
      { audit-id: audit-id }
      {
        batch-id:        batch-id,
        auditor:         tx-sender,
        action:          action,
        previous-status: previous-status,
        new-status:      new-status,
        reason:          reason,
        block-height:    stacks-block-height
      }
    )
    (var-set total-audits (+ (var-get total-audits) u1))
    audit-id
  )
)

;; ============================================================
;; ORACLE MANAGEMENT (owner only)
;; ============================================================

(define-public (register-oracle (oracle principal) (name (string-ascii 64)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? oracles { oracle: oracle })) ERR-ALREADY-EXISTS)
    (map-set oracles
      { oracle: oracle }
      {
        name:          name,
        active:        true,
        total-reports: u0,
        registered-at: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (deactivate-oracle (oracle principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? oracles { oracle: oracle })) ERR-NOT-FOUND)
    (map-set oracles
      { oracle: oracle }
      (merge (unwrap-panic (map-get? oracles { oracle: oracle }))
             { active: false })
    )
    (ok true)
  )
)

(define-public (reactivate-oracle (oracle principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? oracles { oracle: oracle })) ERR-NOT-FOUND)
    (map-set oracles
      { oracle: oracle }
      (merge (unwrap-panic (map-get? oracles { oracle: oracle }))
             { active: true })
    )
    (ok true)
  )
)

;; ============================================================
;; FISHER REGISTRATION
;; ============================================================

(define-public (register-fisher
    (name           (string-ascii 64))
    (vessel-id      (string-ascii 32))
    (license-number (string-ascii 32)))
  (begin
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len vessel-id) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len license-number) u0) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? fishers { fisher: tx-sender })) ERR-ALREADY-EXISTS)
    (map-set fishers
      { fisher: tx-sender }
      {
        name:           name,
        vessel-id:      vessel-id,
        license-number: license-number,
        active:         true,
        registered-at:  stacks-block-height,
        total-catches:  u0
      }
    )
    (map-set fisher-catch-count { fisher: tx-sender } { count: u0 })
    (ok true)
  )
)

(define-public (update-fisher-vessel
    (vessel-id      (string-ascii 32))
    (license-number (string-ascii 32)))
  (begin
    (asserts! (is-registered-fisher tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len vessel-id) u0) ERR-INVALID-PARAMS)
    (map-set fishers
      { fisher: tx-sender }
      (merge (unwrap-panic (map-get? fishers { fisher: tx-sender }))
             { vessel-id: vessel-id, license-number: license-number })
    )
    (ok true)
  )
)

;; ============================================================
;; QUOTA MANAGEMENT (owner only)
;; ============================================================

(define-public (set-species-quota
    (species-code  (string-ascii 16))
    (season-id     uint)
    (max-weight-kg uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len species-code) u0) ERR-INVALID-PARAMS)
    (asserts! (> max-weight-kg u0) ERR-INVALID-PARAMS)
    (map-set species-quotas
      { species-code: species-code, season-id: season-id }
      {
        max-weight-kg:    max-weight-kg,
        caught-weight-kg: u0,
        active:           true,
        set-by:           tx-sender,
        set-at:           stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (deactivate-quota (species-code (string-ascii 16)) (season-id uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts!
      (is-some (map-get? species-quotas { species-code: species-code, season-id: season-id }))
      ERR-NOT-FOUND)
    (map-set species-quotas
      { species-code: species-code, season-id: season-id }
      (merge
        (unwrap-panic (map-get? species-quotas { species-code: species-code, season-id: season-id }))
        { active: false })
    )
    (ok true)
  )
)

;; ============================================================
;; CATCH SUBMISSION
;; ============================================================

(define-public (submit-catch
    (species-code    (string-ascii 16))
    (catch-weight-kg uint)
    (catch-location  (string-ascii 64))
    (season-id       uint)
    (gear-type       (string-ascii 32))
    (notes           (string-ascii 128)))
  (let (
    (fisher-data (unwrap! (map-get? fishers { fisher: tx-sender }) ERR-NOT-AUTHORIZED))
    (catch-id    (get-next-catch-id))
    (quota-key   { species-code: species-code, season-id: season-id })
  )
    (asserts! (get active fisher-data) ERR-NOT-AUTHORIZED)
    (asserts! (> (len species-code) u0) ERR-INVALID-PARAMS)
    (asserts! (> catch-weight-kg u0) ERR-INVALID-PARAMS)
    (asserts! (> (len catch-location) u0) ERR-INVALID-PARAMS)

    ;; Enforce species quota if one exists for this species and season
    (match (map-get? species-quotas quota-key)
      quota-data
        (begin
          (asserts! (get active quota-data) ERR-INVALID-PARAMS)
          (asserts!
            (<= (+ (get caught-weight-kg quota-data) catch-weight-kg)
                (get max-weight-kg quota-data))
            ERR-QUOTA-EXCEEDED)
          (map-set species-quotas quota-key
            (merge quota-data
                   { caught-weight-kg: (+ (get caught-weight-kg quota-data) catch-weight-kg) }))
        )
      true  ;; no quota defined for this species/season - allow
    )

    (map-set catches
      { catch-id: catch-id }
      {
        fisher:            tx-sender,
        vessel-id:         (get vessel-id fisher-data),
        species-code:      species-code,
        catch-weight-kg:   catch-weight-kg,
        catch-location:    catch-location,
        catch-timestamp:   stacks-block-height,
        season-id:         season-id,
        gear-type:         gear-type,
        freshness-status:  FRESHNESS-EXCELLENT,
        compliance-status: COMPLIANCE-PENDING,
        batch-id:          none,
        notes:             notes
      }
    )

    (map-set fishers { fisher: tx-sender }
      (merge fisher-data { total-catches: (+ (get total-catches fisher-data) u1) }))
    (map-set fisher-catch-count { fisher: tx-sender }
      { count: (+ (default-to u0 (get count (map-get? fisher-catch-count { fisher: tx-sender }))) u1) })
    (var-set total-catches (+ (var-get total-catches) u1))

    (ok catch-id)
  )
)

;; ============================================================
;; BATCH MANAGEMENT
;; ============================================================

(define-public (create-batch)
  (begin
    (asserts! (is-registered-fisher tx-sender) ERR-NOT-AUTHORIZED)
    (let ((batch-id (get-next-batch-id)))
      (map-set batches
        { batch-id: batch-id }
        {
          fisher:            tx-sender,
          created-at:        stacks-block-height,
          closed-at:         none,
          status:            BATCH-OPEN,
          catch-count:       u0,
          total-weight-kg:   u0,
          freshness-status:  FRESHNESS-EXCELLENT,
          compliance-status: COMPLIANCE-PENDING,
          attestation-count: u0,
          dispute-reason:    ""
        }
      )
      (var-set total-batches (+ (var-get total-batches) u1))
      (ok batch-id)
    )
  )
)

(define-public (add-catch-to-batch (batch-id uint) (catch-id uint))
  (let (
    (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) ERR-NOT-FOUND))
    (catch-data (unwrap! (map-get? catches  { catch-id: catch-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get fisher batch-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq tx-sender (get fisher catch-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status batch-data) BATCH-OPEN) ERR-BATCH-CLOSED)
    (asserts! (is-none (get batch-id catch-data)) ERR-ALREADY-EXISTS)
    (asserts!
      (<= (- stacks-block-height (get catch-timestamp catch-data)) MAX-FRESHNESS-BLOCKS)
      ERR-CATCH-EXPIRED)

    (map-set batch-catches { batch-id: batch-id, catch-id: catch-id } { included: true })
    (map-set catches { catch-id: catch-id }
      (merge catch-data { batch-id: (some batch-id) }))
    (map-set batches { batch-id: batch-id }
      (merge batch-data {
        catch-count:     (+ (get catch-count batch-data) u1),
        total-weight-kg: (+ (get total-weight-kg batch-data) (get catch-weight-kg catch-data))
      })
    )
    (ok true)
  )
)

(define-public (close-batch (batch-id uint))
  (let ((batch-data (unwrap! (map-get? batches { batch-id: batch-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get fisher batch-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status batch-data) BATCH-OPEN) ERR-BATCH-CLOSED)
    (asserts! (> (get catch-count batch-data) u0) ERR-INVALID-PARAMS)

    (map-set batches { batch-id: batch-id }
      (merge batch-data {
        status:    BATCH-CLOSED,
        closed-at: (some stacks-block-height)
      })
    )
    (ok (record-audit-entry
          batch-id
          "BATCH-CLOSED"
          BATCH-OPEN
          BATCH-CLOSED
          "Fisher closed batch for oracle review"))
  )
)

;; ============================================================
;; ORACLE ATTESTATION
;; ============================================================

(define-public (attest-batch
    (batch-id         uint)
    (freshness-score  uint)
    (compliance-score uint)
    (passed           bool)
    (notes            (string-ascii 128)))
  (let (
    (batch-data  (unwrap! (map-get? batches  { batch-id: batch-id })   ERR-NOT-FOUND))
    (oracle-data (unwrap! (map-get? oracles  { oracle: tx-sender })    ERR-ORACLE-NOT-REGISTERED))
  )
    (asserts! (get active oracle-data) ERR-ORACLE-NOT-REGISTERED)
    (asserts! (is-eq (get status batch-data) BATCH-CLOSED) ERR-INVALID-STATUS)
    (asserts! (freshness-valid freshness-score) ERR-INVALID-PARAMS)
    (asserts! (compliance-valid compliance-score) ERR-INVALID-PARAMS)
    (asserts!
      (is-none (map-get? oracle-attestations { batch-id: batch-id, oracle: tx-sender }))
      ERR-ALREADY-ATTESTED)

    (map-set oracle-attestations
      { batch-id: batch-id, oracle: tx-sender }
      {
        freshness-score:  freshness-score,
        compliance-score: compliance-score,
        attested-at:      stacks-block-height,
        notes:            notes,
        passed:           passed
      }
    )
    (map-set oracles { oracle: tx-sender }
      (merge oracle-data { total-reports: (+ (get total-reports oracle-data) u1) }))

    (let ((new-count (+ (get attestation-count batch-data) u1)))
      (map-set batches { batch-id: batch-id }
        (merge batch-data {
          attestation-count: new-count,
          freshness-status:  freshness-score,
          compliance-status: compliance-score
        })
      )
      (ok {
        audit-id:          (record-audit-entry
                              batch-id
                              "ORACLE-ATTESTED"
                              (get compliance-status batch-data)
                              compliance-score
                              notes),
        attestation-count: new-count
      })
    )
  )
)

;; ============================================================
;; DISPUTE MANAGEMENT
;; ============================================================

(define-public (raise-dispute (batch-id uint) (reason (string-ascii 128)))
  (let ((batch-data (unwrap! (map-get? batches { batch-id: batch-id }) ERR-NOT-FOUND)))
    (asserts!
      (or (is-eq tx-sender (get fisher batch-data)) (is-contract-owner))
      ERR-NOT-AUTHORIZED)
    (asserts! (> (len reason) u0) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? disputes { batch-id: batch-id })) ERR-ALREADY-EXISTS)

    (map-set disputes { batch-id: batch-id }
      {
        raised-by:   tx-sender,
        raised-at:   stacks-block-height,
        reason:      reason,
        resolved:    false,
        resolved-at: none,
        resolution:  ""
      }
    )
    (map-set batches { batch-id: batch-id }
      (merge batch-data { status: BATCH-DISPUTED, dispute-reason: reason }))

    (ok (record-audit-entry
          batch-id
          "DISPUTE-RAISED"
          (get status batch-data)
          BATCH-DISPUTED
          reason))
  )
)

(define-public (resolve-dispute
    (batch-id              uint)
    (resolution            (string-ascii 128))
    (new-compliance-status uint))
  (let (
    (batch-data   (unwrap! (map-get? batches   { batch-id: batch-id }) ERR-NOT-FOUND))
    (dispute-data (unwrap! (map-get? disputes   { batch-id: batch-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (get resolved dispute-data)) ERR-INVALID-STATUS)
    (asserts! (compliance-valid new-compliance-status) ERR-INVALID-PARAMS)
    (asserts! (> (len resolution) u0) ERR-INVALID-PARAMS)

    (map-set disputes { batch-id: batch-id }
      (merge dispute-data {
        resolved:    true,
        resolved-at: (some stacks-block-height),
        resolution:  resolution
      })
    )
    (map-set batches { batch-id: batch-id }
      (merge batch-data {
        status:            BATCH-CLOSED,
        compliance-status: new-compliance-status
      })
    )
    (ok (record-audit-entry
          batch-id
          "DISPUTE-RESOLVED"
          (get compliance-status batch-data)
          new-compliance-status
          resolution))
  )
)

;; ============================================================
;; COMPLIANCE OVERRIDE (owner only - for regulatory intervention)
;; ============================================================

(define-public (override-compliance-status
    (batch-id   uint)
    (new-status uint)
    (reason     (string-ascii 128)))
  (let ((batch-data (unwrap! (map-get? batches { batch-id: batch-id }) ERR-NOT-FOUND)))
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (compliance-valid new-status) ERR-INVALID-PARAMS)
    (asserts! (> (len reason) u0) ERR-INVALID-PARAMS)

    (let ((old-status (get compliance-status batch-data)))
      (map-set batches { batch-id: batch-id }
        (merge batch-data { compliance-status: new-status }))
      (ok (record-audit-entry
            batch-id
            "COMPLIANCE-OVERRIDE"
            old-status
            new-status
            reason))
    )
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-catch (catch-id uint))
  (map-get? catches { catch-id: catch-id })
)

(define-read-only (get-batch (batch-id uint))
  (map-get? batches { batch-id: batch-id })
)

(define-read-only (get-oracle (oracle principal))
  (map-get? oracles { oracle: oracle })
)

(define-read-only (get-fisher (fisher principal))
  (map-get? fishers { fisher: fisher })
)

(define-read-only (get-oracle-attestation (batch-id uint) (oracle principal))
  (map-get? oracle-attestations { batch-id: batch-id, oracle: oracle })
)

(define-read-only (get-audit-record (audit-id uint))
  (map-get? audit-records { audit-id: audit-id })
)

(define-read-only (get-species-quota (species-code (string-ascii 16)) (season-id uint))
  (map-get? species-quotas { species-code: species-code, season-id: season-id })
)

(define-read-only (get-dispute (batch-id uint))
  (map-get? disputes { batch-id: batch-id })
)

(define-read-only (is-catch-in-batch (batch-id uint) (catch-id uint))
  (default-to false
    (get included (map-get? batch-catches { batch-id: batch-id, catch-id: catch-id })))
)

(define-read-only (get-contract-stats)
  {
    total-batches: (var-get total-batches),
    total-catches: (var-get total-catches),
    total-audits:  (var-get total-audits),
    next-batch-id: (var-get next-batch-id),
    next-catch-id: (var-get next-catch-id),
    next-audit-id: (var-get next-audit-id)
  }
)

(define-read-only (get-fisher-catch-count (fisher principal))
  (default-to u0 (get count (map-get? fisher-catch-count { fisher: fisher })))
)

(define-read-only (batch-has-enough-attestations (batch-id uint))
  (match (map-get? batches { batch-id: batch-id })
    batch-data (>= (get attestation-count batch-data) MIN-ORACLE-ATTESTATIONS)
    false
  )
)

(define-read-only (is-catch-fresh (catch-id uint))
  (match (map-get? catches { catch-id: catch-id })
    catch-data
      (<= (- stacks-block-height (get catch-timestamp catch-data)) MAX-FRESHNESS-BLOCKS)
    false
  )
)

(define-read-only (get-quota-utilization (species-code (string-ascii 16)) (season-id uint))
  (match (map-get? species-quotas { species-code: species-code, season-id: season-id })
    quota-data
      (some {
        max-weight-kg:    (get max-weight-kg quota-data),
        caught-weight-kg: (get caught-weight-kg quota-data),
        remaining-kg:     (- (get max-weight-kg quota-data) (get caught-weight-kg quota-data)),
        active:           (get active quota-data)
      })
    none
  )
)

(define-read-only (batch-compliance-summary (batch-id uint))
  (match (map-get? batches { batch-id: batch-id })
    batch-data
      (some {
        fisher:            (get fisher batch-data),
        status:            (get status batch-data),
        freshness-status:  (get freshness-status batch-data),
        compliance-status: (get compliance-status batch-data),
        attestation-count: (get attestation-count batch-data),
        fully-attested:    (>= (get attestation-count batch-data) MIN-ORACLE-ATTESTATIONS),
        catch-count:       (get catch-count batch-data),
        total-weight-kg:   (get total-weight-kg batch-data),
        created-at:        (get created-at batch-data),
        closed-at:         (get closed-at batch-data)
      })
    none
  )
)
