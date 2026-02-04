;; CleanX Sanitation Tracker Smart Contract
;; Tracks sanitation facilities, inspections, maintenance, and user feedback

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-facility-not-found (err u102))
(define-constant err-facility-exists (err u103))
(define-constant err-invalid-score (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-inspector-not-authorized (err u106))
(define-constant err-invalid-capacity (err u107))
(define-constant err-invalid-maintenance-type (err u108))
(define-constant err-no-inspections (err u109))
(define-constant err-insufficient-balance (err u110))

;; Facility status constants
(define-constant status-active u1)
(define-constant status-maintenance u2)
(define-constant status-closed u3)

;; Maintenance type constants
(define-constant maintenance-cleaning u1)
(define-constant maintenance-repair u2)
(define-constant maintenance-restocking u3)

;; Reward multiplier for inspection scores (microstacks per point)
(define-constant reward-multiplier u1000)

;; Data Variables
(define-data-var facility-counter uint u0)
(define-data-var inspection-counter uint u0)
(define-data-var maintenance-counter uint u0)
(define-data-var report-counter uint u0)
(define-data-var reward-pool uint u0)

;; Data Maps

;; Facility registry
(define-map facilities
  { facility-id: uint }
  {
    owner: principal,
    name: (string-ascii 100),
    location: (string-ascii 200),
    capacity: uint,
    status: uint,
    registration-height: uint,
    total-inspections: uint,
    total-maintenance: uint,
    accumulated-score: uint
  }
)

;; Authorized inspectors
(define-map authorized-inspectors
  { inspector: principal }
  { authorized: bool, authorization-height: uint }
)

;; Inspection records
(define-map inspections
  { inspection-id: uint }
  {
    facility-id: uint,
    inspector: principal,
    hygiene-score: uint,
    accessibility-score: uint,
    functionality-score: uint,
    notes: (string-ascii 500),
    inspection-height: uint,
    passed: bool
  }
)

;; Facility inspection index (tracks all inspections for a facility)
(define-map facility-inspections
  { facility-id: uint, inspection-index: uint }
  { inspection-id: uint }
)

;; Maintenance logs
(define-map maintenance-logs
  { maintenance-id: uint }
  {
    facility-id: uint,
    worker: principal,
    maintenance-type: uint,
    description: (string-ascii 300),
    cost: uint,
    maintenance-height: uint
  }
)

;; Facility maintenance index
(define-map facility-maintenance
  { facility-id: uint, maintenance-index: uint }
  { maintenance-id: uint }
)

;; User reports
(define-map user-reports
  { report-id: uint }
  {
    facility-id: uint,
    reporter: principal,
    cleanliness-rating: uint,
    issue-description: (string-ascii 400),
    urgent: bool,
    report-height: uint
  }
)

;; Facility reports index
(define-map facility-reports
  { facility-id: uint, report-index: uint }
  { report-id: uint }
)

;; Facility rewards tracking
(define-map facility-rewards
  { facility-id: uint }
  { total-rewards: uint, last-claim-height: uint }
)

;; Private Functions

;; Validate facility status
(define-private (is-valid-status (status uint))
  (or (is-eq status status-active)
      (or (is-eq status status-maintenance)
          (is-eq status status-closed)))
)

;; Validate maintenance type
(define-private (is-valid-maintenance-type (mtype uint))
  (or (is-eq mtype maintenance-cleaning)
      (or (is-eq mtype maintenance-repair)
          (is-eq mtype maintenance-restocking)))
)

;; Validate score range (0-100)
(define-private (is-valid-score (score uint))
  (and (>= score u0) (<= score u100))
)

;; Calculate average inspection score
(define-private (calculate-average-score (hygiene uint) (accessibility uint) (functionality uint))
  (/ (+ (+ hygiene accessibility) functionality) u3)
)

;; Check if inspection passes (average >= 70)
(define-private (inspection-passes (hygiene uint) (accessibility uint) (functionality uint))
  (>= (calculate-average-score hygiene accessibility functionality) u70)
)

;; Public Functions

;; Register a new sanitation facility
(define-public (register-facility (name (string-ascii 100)) (location (string-ascii 200)) (capacity uint))
  (let
    (
      (new-facility-id (+ (var-get facility-counter) u1))
    )
    (asserts! (> capacity u0) err-invalid-capacity)
    (asserts! (is-none (map-get? facilities { facility-id: new-facility-id })) err-facility-exists)
    
    (map-set facilities
      { facility-id: new-facility-id }
      {
        owner: tx-sender,
        name: name,
        location: location,
        capacity: capacity,
        status: status-active,
        registration-height: burn-block-height,
        total-inspections: u0,
        total-maintenance: u0,
        accumulated-score: u0
      }
    )
    
    (map-set facility-rewards
      { facility-id: new-facility-id }
      { total-rewards: u0, last-claim-height: burn-block-height }
    )
    
    (var-set facility-counter new-facility-id)
    (ok new-facility-id)
  )
)

;; Update facility status
(define-public (update-facility-status (facility-id uint) (new-status uint))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
    )
    (asserts! (is-eq tx-sender (get owner facility)) err-not-authorized)
    (asserts! (is-valid-status new-status) err-invalid-status)
    
    (map-set facilities
      { facility-id: facility-id }
      (merge facility { status: new-status })
    )
    (ok true)
  )
)

;; Authorize an inspector
(define-public (authorize-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-inspectors
      { inspector: inspector }
      { authorized: true, authorization-height: burn-block-height }
    )
    (ok true)
  )
)

;; Revoke inspector authorization
(define-public (revoke-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-inspectors
      { inspector: inspector }
      { authorized: false, authorization-height: burn-block-height }
    )
    (ok true)
  )
)

;; Record an inspection
(define-public (record-inspection 
    (facility-id uint) 
    (hygiene-score uint) 
    (accessibility-score uint) 
    (functionality-score uint)
    (notes (string-ascii 500)))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
      (inspector-auth (unwrap! (map-get? authorized-inspectors { inspector: tx-sender }) err-inspector-not-authorized))
      (new-inspection-id (+ (var-get inspection-counter) u1))
      (facility-inspection-count (get total-inspections facility))
      (average-score (calculate-average-score hygiene-score accessibility-score functionality-score))
      (passed (inspection-passes hygiene-score accessibility-score functionality-score))
    )
    (asserts! (get authorized inspector-auth) err-inspector-not-authorized)
    (asserts! (is-valid-score hygiene-score) err-invalid-score)
    (asserts! (is-valid-score accessibility-score) err-invalid-score)
    (asserts! (is-valid-score functionality-score) err-invalid-score)
    
    ;; Store inspection record
    (map-set inspections
      { inspection-id: new-inspection-id }
      {
        facility-id: facility-id,
        inspector: tx-sender,
        hygiene-score: hygiene-score,
        accessibility-score: accessibility-score,
        functionality-score: functionality-score,
        notes: notes,
        inspection-height: burn-block-height,
        passed: passed
      }
    )
    
    ;; Link inspection to facility
    (map-set facility-inspections
      { facility-id: facility-id, inspection-index: facility-inspection-count }
      { inspection-id: new-inspection-id }
    )
    
    ;; Update facility stats
    (map-set facilities
      { facility-id: facility-id }
      (merge facility {
        total-inspections: (+ facility-inspection-count u1),
        accumulated-score: (+ (get accumulated-score facility) average-score)
      })
    )
    
    (var-set inspection-counter new-inspection-id)
    (ok new-inspection-id)
  )
)

;; Log maintenance activity
(define-public (log-maintenance 
    (facility-id uint)
    (maintenance-type uint)
    (description (string-ascii 300))
    (cost uint))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
      (new-maintenance-id (+ (var-get maintenance-counter) u1))
      (facility-maintenance-count (get total-maintenance facility))
    )
    (asserts! (is-valid-maintenance-type maintenance-type) err-invalid-maintenance-type)
    
    ;; Store maintenance log
    (map-set maintenance-logs
      { maintenance-id: new-maintenance-id }
      {
        facility-id: facility-id,
        worker: tx-sender,
        maintenance-type: maintenance-type,
        description: description,
        cost: cost,
        maintenance-height: burn-block-height
      }
    )
    
    ;; Link maintenance to facility
    (map-set facility-maintenance
      { facility-id: facility-id, maintenance-index: facility-maintenance-count }
      { maintenance-id: new-maintenance-id }
    )
    
    ;; Update facility stats
    (map-set facilities
      { facility-id: facility-id }
      (merge facility { total-maintenance: (+ facility-maintenance-count u1) })
    )
    
    (var-set maintenance-counter new-maintenance-id)
    (ok new-maintenance-id)
  )
)

;; Submit user report
(define-public (submit-user-report
    (facility-id uint)
    (cleanliness-rating uint)
    (issue-description (string-ascii 400))
    (urgent bool))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
      (new-report-id (+ (var-get report-counter) u1))
      (report-count u0) ;; Simplified - in production would track per facility
    )
    (asserts! (is-valid-score cleanliness-rating) err-invalid-score)
    
    ;; Store report
    (map-set user-reports
      { report-id: new-report-id }
      {
        facility-id: facility-id,
        reporter: tx-sender,
        cleanliness-rating: cleanliness-rating,
        issue-description: issue-description,
        urgent: urgent,
        report-height: burn-block-height
      }
    )
    
    ;; Link report to facility
    (map-set facility-reports
      { facility-id: facility-id, report-index: report-count }
      { report-id: new-report-id }
    )
    
    (var-set report-counter new-report-id)
    (ok new-report-id)
  )
)

;; Add funds to reward pool (owner only)
(define-public (fund-reward-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set reward-pool (+ (var-get reward-pool) amount))
    (ok true)
  )
)

;; Claim rewards for facility owner based on inspection scores
(define-public (claim-facility-rewards (facility-id uint))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
      (rewards-info (unwrap! (map-get? facility-rewards { facility-id: facility-id }) err-facility-not-found))
      (total-inspections (get total-inspections facility))
      (accumulated-score (get accumulated-score facility))
      (reward-amount (if (> total-inspections u0)
                        (* (/ accumulated-score total-inspections) reward-multiplier)
                        u0))
      (current-pool (var-get reward-pool))
    )
    (asserts! (is-eq tx-sender (get owner facility)) err-not-authorized)
    (asserts! (>= current-pool reward-amount) err-insufficient-balance)
    (asserts! (> total-inspections u0) err-no-inspections)
    
    ;; Update reward pool
    (var-set reward-pool (- current-pool reward-amount))
    
    ;; Update facility rewards
    (map-set facility-rewards
      { facility-id: facility-id }
      {
        total-rewards: (+ (get total-rewards rewards-info) reward-amount),
        last-claim-height: burn-block-height
      }
    )
    
    (ok reward-amount)
  )
)

;; Read-only Functions

;; Get facility details
(define-read-only (get-facility-details (facility-id uint))
  (map-get? facilities { facility-id: facility-id })
)

;; Get inspection details
(define-read-only (get-inspection-details (inspection-id uint))
  (map-get? inspections { inspection-id: inspection-id })
)

;; Get facility inspection by index
(define-read-only (get-facility-inspection (facility-id uint) (inspection-index uint))
  (match (map-get? facility-inspections { facility-id: facility-id, inspection-index: inspection-index })
    inspection-link (map-get? inspections { inspection-id: (get inspection-id inspection-link) })
    none
  )
)

;; Get maintenance log details
(define-read-only (get-maintenance-details (maintenance-id uint))
  (map-get? maintenance-logs { maintenance-id: maintenance-id })
)

;; Get facility maintenance by index
(define-read-only (get-facility-maintenance-log (facility-id uint) (maintenance-index uint))
  (match (map-get? facility-maintenance { facility-id: facility-id, maintenance-index: maintenance-index })
    maintenance-link (map-get? maintenance-logs { maintenance-id: (get maintenance-id maintenance-link) })
    none
  )
)

;; Get user report details
(define-read-only (get-report-details (report-id uint))
  (map-get? user-reports { report-id: report-id })
)

;; Get facility report by index
(define-read-only (get-facility-report (facility-id uint) (report-index uint))
  (match (map-get? facility-reports { facility-id: facility-id, report-index: report-index })
    report-link (map-get? user-reports { report-id: (get report-id report-link) })
    none
  )
)

;; Check if address is authorized inspector
(define-read-only (is-authorized-inspector (inspector principal))
  (match (map-get? authorized-inspectors { inspector: inspector })
    auth-info (get authorized auth-info)
    false
  )
)

;; Get facility average rating
(define-read-only (get-facility-rating (facility-id uint))
  (match (map-get? facilities { facility-id: facility-id })
    facility (if (> (get total-inspections facility) u0)
              (ok (/ (get accumulated-score facility) (get total-inspections facility)))
              err-no-inspections)
    err-facility-not-found
  )
)

;; Get facility rewards info
(define-read-only (get-facility-rewards-info (facility-id uint))
  (map-get? facility-rewards { facility-id: facility-id })
)

;; Get current counters
(define-read-only (get-facility-count)
  (ok (var-get facility-counter))
)

(define-read-only (get-inspection-count)
  (ok (var-get inspection-counter))
)

(define-read-only (get-maintenance-count)
  (ok (var-get maintenance-counter))
)

(define-read-only (get-report-count)
  (ok (var-get report-counter))
)

(define-read-only (get-reward-pool-balance)
  (ok (var-get reward-pool))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)

