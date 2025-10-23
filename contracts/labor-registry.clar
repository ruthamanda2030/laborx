;; LaborX - Blockchain Labour Rights Registry
;; A decentralized worker protection ledger for documenting labor rights and employment records

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-input (err u105))

;; Data Variables
(define-data-var worker-count uint u0)
(define-data-var employment-record-count uint u0)
(define-data-var violation-count uint u0)
(define-data-var dispute-count uint u0)

;; Data Maps

;; Worker Registry
(define-map workers
  principal
  {
    name: (string-ascii 100),
    registered-at: uint,
    verified: bool,
    active: bool,
    skill-tags: (string-ascii 200),
    total-employments: uint,
    reputation-score: uint
  }
)

;; Employment Records
(define-map employment-records
  uint
  {
    worker: principal,
    employer: principal,
    position: (string-ascii 100),
    start-date: uint,
    end-date: (optional uint),
    status: (string-ascii 20),
    wage-amount: uint,
    created-at: uint,
    terminated-by: (optional principal)
  }
)

;; Worker Employment Index
(define-map worker-employments
  { worker: principal, index: uint }
  uint
)

;; Violations Registry
(define-map violations
  uint
  {
    reporter: principal,
    employer: principal,
    violation-type: (string-ascii 50),
    description: (string-ascii 500),
    severity: uint,
    reported-at: uint,
    verified: bool,
    evidence-hash: (string-ascii 64)
  }
)

;; Employer Violations Index
(define-map employer-violations
  { employer: principal, index: uint }
  uint
)

;; Employer Violation Counts
(define-map employer-violation-count
  principal
  uint
)

;; Disputes
(define-map disputes
  uint
  {
    worker: principal,
    employer: principal,
    employment-id: uint,
    dispute-type: (string-ascii 50),
    description: (string-ascii 500),
    filed-at: uint,
    status: (string-ascii 20),
    resolution: (optional (string-ascii 500)),
    resolved-at: (optional uint)
  }
)

;; Employer Reputation
(define-map employer-reputation
  principal
  {
    total-employees: uint,
    active-disputes: uint,
    resolved-disputes: uint,
    violation-count: uint,
    reputation-score: uint
  }
)

;; Read-only functions

(define-read-only (get-worker (worker-address principal))
  (map-get? workers worker-address)
)

(define-read-only (get-employment-record (record-id uint))
  (map-get? employment-records record-id)
)

(define-read-only (get-worker-employment (worker-address principal) (index uint))
  (map-get? worker-employments { worker: worker-address, index: index })
)

(define-read-only (get-violation (violation-id uint))
  (map-get? violations violation-id)
)

(define-read-only (get-employer-violation (employer-address principal) (index uint))
  (map-get? employer-violations { employer: employer-address, index: index })
)

(define-read-only (get-employer-violation-count (employer-address principal))
  (default-to u0 (map-get? employer-violation-count employer-address))
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes dispute-id)
)

(define-read-only (get-employer-reputation (employer-address principal))
  (map-get? employer-reputation employer-address)
)

(define-read-only (get-worker-count)
  (var-get worker-count)
)

(define-read-only (get-employment-record-count)
  (var-get employment-record-count)
)

(define-read-only (get-violation-count)
  (var-get violation-count)
)

(define-read-only (get-dispute-count)
  (var-get dispute-count)
)

(define-read-only (is-worker-registered (worker-address principal))
  (is-some (map-get? workers worker-address))
)

(define-read-only (calculate-employer-score (employer-address principal))
  (let
    (
      (rep (default-to 
        { total-employees: u0, active-disputes: u0, resolved-disputes: u0, 
          violation-count: u0, reputation-score: u0 }
        (map-get? employer-reputation employer-address)))
      (vio-count (get violation-count rep))
      (dispute-count-val (get active-disputes rep))
      (employees (get total-employees rep))
    )
    (if (is-eq employees u0)
      u100
      (let
        (
          (penalty (+ (* vio-count u10) (* dispute-count-val u5)))
          (base-score u100)
        )
        (if (> penalty base-score)
          u0
          (- base-score penalty)
        )
      )
    )
  )
)

;; Public functions

;; Register a new worker
(define-public (register-worker (name (string-ascii 100)) (skill-tags (string-ascii 200)))
  (let
    (
      (worker-address tx-sender)
    )
    (asserts! (is-none (map-get? workers worker-address)) err-already-exists)
    (asserts! (> (len name) u0) err-invalid-input)
    
    (map-set workers worker-address
      {
        name: name,
        registered-at: stacks-block-height,
        verified: false,
        active: true,
        skill-tags: skill-tags,
        total-employments: u0,
        reputation-score: u100
      }
    )
    (var-set worker-count (+ (var-get worker-count) u1))
    (ok true)
  )
)

;; Update worker profile
(define-public (update-worker-profile (skill-tags (string-ascii 200)))
  (let
    (
      (worker-address tx-sender)
      (worker-data (unwrap! (map-get? workers worker-address) err-not-found))
    )
    (map-set workers worker-address
      (merge worker-data { skill-tags: skill-tags })
    )
    (ok true)
  )
)

;; Verify a worker (only contract owner)
(define-public (verify-worker (worker-address principal))
  (let
    (
      (worker-data (unwrap! (map-get? workers worker-address) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set workers worker-address
      (merge worker-data { verified: true })
    )
    (ok true)
  )
)

;; Create an employment record
(define-public (create-employment-record 
  (worker-address principal)
  (position (string-ascii 100))
  (wage-amount uint)
)
  (let
    (
      (employer-address tx-sender)
      (record-id (var-get employment-record-count))
      (worker-data (unwrap! (map-get? workers worker-address) err-not-found))
      (worker-emp-count (get total-employments worker-data))
    )
    (asserts! (> (len position) u0) err-invalid-input)
    (asserts! (> wage-amount u0) err-invalid-input)
    
    ;; Create employment record
    (map-set employment-records record-id
      {
        worker: worker-address,
        employer: employer-address,
        position: position,
        start-date: stacks-block-height,
        end-date: none,
        status: "active",
        wage-amount: wage-amount,
        created-at: stacks-block-height,
        terminated-by: none
      }
    )
    
    ;; Index employment for worker
    (map-set worker-employments 
      { worker: worker-address, index: worker-emp-count }
      record-id
    )
    
    ;; Update worker stats
    (map-set workers worker-address
      (merge worker-data { total-employments: (+ worker-emp-count u1) })
    )
    
    ;; Update employer reputation
    (let
      (
        (employer-rep (default-to
          { total-employees: u0, active-disputes: u0, resolved-disputes: u0,
            violation-count: u0, reputation-score: u100 }
          (map-get? employer-reputation employer-address)
        ))
      )
      (map-set employer-reputation employer-address
        (merge employer-rep { total-employees: (+ (get total-employees employer-rep) u1) })
      )
    )
    
    (var-set employment-record-count (+ record-id u1))
    (ok record-id)
  )
)

;; Terminate employment
(define-public (terminate-employment (record-id uint))
  (let
    (
      (record (unwrap! (map-get? employment-records record-id) err-not-found))
    )
    (asserts! 
      (or (is-eq tx-sender (get worker record))
          (is-eq tx-sender (get employer record)))
      err-unauthorized
    )
    (asserts! (is-eq (get status record) "active") err-invalid-status)
    
    (map-set employment-records record-id
      (merge record {
        end-date: (some stacks-block-height),
        status: "terminated",
        terminated-by: (some tx-sender)
      })
    )
    (ok true)
  )
)

;; Report a violation
(define-public (report-violation
  (employer-address principal)
  (violation-type (string-ascii 50))
  (description (string-ascii 500))
  (severity uint)
  (evidence-hash (string-ascii 64))
)
  (let
    (
      (reporter tx-sender)
      (violation-id (var-get violation-count))
      (employer-vio-count (default-to u0 (map-get? employer-violation-count employer-address)))
    )
    (asserts! (is-some (map-get? workers reporter)) err-unauthorized)
    (asserts! (> (len violation-type) u0) err-invalid-input)
    (asserts! (> (len description) u0) err-invalid-input)
    (asserts! (<= severity u10) err-invalid-input)
    
    ;; Create violation record
    (map-set violations violation-id
      {
        reporter: reporter,
        employer: employer-address,
        violation-type: violation-type,
        description: description,
        severity: severity,
        reported-at: stacks-block-height,
        verified: false,
        evidence-hash: evidence-hash
      }
    )
    
    ;; Index violation for employer
    (map-set employer-violations
      { employer: employer-address, index: employer-vio-count }
      violation-id
    )
    
    ;; Update employer violation count
    (map-set employer-violation-count employer-address (+ employer-vio-count u1))
    
    ;; Update employer reputation
    (let
      (
        (employer-rep (default-to
          { total-employees: u0, active-disputes: u0, resolved-disputes: u0,
            violation-count: u0, reputation-score: u100 }
          (map-get? employer-reputation employer-address)
        ))
      )
      (map-set employer-reputation employer-address
        (merge employer-rep { 
          violation-count: (+ (get violation-count employer-rep) u1),
          reputation-score: (calculate-employer-score employer-address)
        })
      )
    )
    
    (var-set violation-count (+ violation-id u1))
    (ok violation-id)
  )
)

;; Verify a violation (only contract owner)
(define-public (verify-violation (violation-id uint))
  (let
    (
      (violation-data (unwrap! (map-get? violations violation-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set violations violation-id
      (merge violation-data { verified: true })
    )
    (ok true)
  )
)

;; File a dispute
(define-public (file-dispute
  (employer-address principal)
  (employment-id uint)
  (dispute-type (string-ascii 50))
  (description (string-ascii 500))
)
  (let
    (
      (worker-address tx-sender)
      (dispute-id (var-get dispute-count))
      (employment (unwrap! (map-get? employment-records employment-id) err-not-found))
    )
    (asserts! (is-some (map-get? workers worker-address)) err-unauthorized)
    (asserts! (is-eq (get worker employment) worker-address) err-unauthorized)
    (asserts! (is-eq (get employer employment) employer-address) err-unauthorized)
    (asserts! (> (len dispute-type) u0) err-invalid-input)
    (asserts! (> (len description) u0) err-invalid-input)
    
    ;; Create dispute record
    (map-set disputes dispute-id
      {
        worker: worker-address,
        employer: employer-address,
        employment-id: employment-id,
        dispute-type: dispute-type,
        description: description,
        filed-at: stacks-block-height,
        status: "pending",
        resolution: none,
        resolved-at: none
      }
    )
    
    ;; Update employer reputation
    (let
      (
        (employer-rep (default-to
          { total-employees: u0, active-disputes: u0, resolved-disputes: u0,
            violation-count: u0, reputation-score: u100 }
          (map-get? employer-reputation employer-address)
        ))
      )
      (map-set employer-reputation employer-address
        (merge employer-rep { 
          active-disputes: (+ (get active-disputes employer-rep) u1),
          reputation-score: (calculate-employer-score employer-address)
        })
      )
    )
    
    (var-set dispute-count (+ dispute-id u1))
    (ok dispute-id)
  )
)

;; Resolve a dispute (only contract owner)
(define-public (resolve-dispute
  (dispute-id uint)
  (resolution (string-ascii 500))
)
  (let
    (
      (dispute-data (unwrap! (map-get? disputes dispute-id) err-not-found))
      (employer-address (get employer dispute-data))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status dispute-data) "pending") err-invalid-status)
    
    ;; Update dispute
    (map-set disputes dispute-id
      (merge dispute-data {
        status: "resolved",
        resolution: (some resolution),
        resolved-at: (some stacks-block-height)
      })
    )
    
    ;; Update employer reputation
    (let
      (
        (employer-rep (unwrap! (map-get? employer-reputation employer-address) err-not-found))
      )
      (map-set employer-reputation employer-address
        (merge employer-rep {
          active-disputes: (- (get active-disputes employer-rep) u1),
          resolved-disputes: (+ (get resolved-disputes employer-rep) u1),
          reputation-score: (calculate-employer-score employer-address)
        })
      )
    )
    
    (ok true)
  )
)

;; Deactivate worker account
(define-public (deactivate-worker)
  (let
    (
      (worker-address tx-sender)
      (worker-data (unwrap! (map-get? workers worker-address) err-not-found))
    )
    (map-set workers worker-address
      (merge worker-data { active: false })
    )
    (ok true)
  )
)

;; Reactivate worker account
(define-public (reactivate-worker)
  (let
    (
      (worker-address tx-sender)
      (worker-data (unwrap! (map-get? workers worker-address) err-not-found))
    )
    (map-set workers worker-address
      (merge worker-data { active: true })
    )
    (ok true)
  )
)

;; title: labor-registry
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

