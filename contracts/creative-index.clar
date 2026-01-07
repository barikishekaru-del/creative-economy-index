;; Creative Economy Index - Track performance metrics across creative industry sectors
;; This contract enables decentralized tracking and analysis of creative economy health

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_SECTOR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_WEIGHT (err u102))
(define-constant ERR_INVALID_SCORE (err u103))
(define-constant ERR_PROVIDER_NOT_AUTHORIZED (err u104))
(define-constant ERR_SECTOR_ALREADY_EXISTS (err u105))
(define-constant ERR_INVALID_PARAMETERS (err u106))
(define-constant ERR_CONTRACT_PAUSED (err u107))
(define-constant ERR_INSUFFICIENT_DATA (err u108))
(define-constant ERR_SNAPSHOT_NOT_FOUND (err u109))
(define-constant ERR_PROVIDER_ALREADY_EXISTS (err u110))

(define-constant MAX_WEIGHT u10000) ;; 100% in basis points
(define-constant MIN_SECTORS_FOR_INDEX u3)
(define-constant MAX_SCORE u10000)
(define-constant SCORE_PRECISION u100)

;; Data Variables
(define-data-var contract-admin principal CONTRACT_OWNER)
(define-data-var is-paused bool false)
(define-data-var total-sectors uint u0)
(define-data-var current-index-value uint u0)
(define-data-var last-index-update uint u0)
(define-data-var snapshot-counter uint u0)
(define-data-var total-weight uint u0)

;; Data Maps

;; Sector registry - stores information about each creative sector
(define-map sectors
  { sector-id: uint }
  {
    name: (string-ascii 50),
    weight: uint,
    performance-score: uint,
    revenue-indicator: uint,
    growth-rate: uint,
    engagement-metric: uint,
    last-update: uint,
    is-active: bool,
    data-points: uint
  }
)

;; Sector name to ID mapping
(define-map sector-name-to-id
  { name: (string-ascii 50) }
  { sector-id: uint }
)

;; Authorized data providers
(define-map data-providers
  { provider: principal }
  {
    is-authorized: bool,
    reputation-score: uint,
    submissions-count: uint,
    last-submission: uint,
    sectors-authorized: (list 10 uint)
  }
)

;; Historical index snapshots
(define-map index-snapshots
  { snapshot-id: uint }
  {
    index-value: uint,
    timestamp: uint,
    block-height: uint,
    sectors-included: uint,
    total-weight: uint
  }
)

;; Sector performance history
(define-map sector-history
  { sector-id: uint, timestamp: uint }
  {
    performance-score: uint,
    revenue-indicator: uint,
    growth-rate: uint,
    engagement-metric: uint
  }
)

;; Admin authorization map
(define-map administrators
  { admin: principal }
  { authorized: bool }
)

;; Read-only functions

;; Get sector details by ID
(define-read-only (get-sector (sector-id uint))
  (map-get? sectors { sector-id: sector-id })
)

;; Get sector ID by name
(define-read-only (get-sector-id (name (string-ascii 50)))
  (map-get? sector-name-to-id { name: name })
)

;; Get current index value
(define-read-only (get-current-index)
  (ok {
    index-value: (var-get current-index-value),
    last-update: (var-get last-index-update),
    total-sectors: (var-get total-sectors),
    total-weight: (var-get total-weight)
  })
)

;; Get historical snapshot
(define-read-only (get-snapshot (snapshot-id uint))
  (map-get? index-snapshots { snapshot-id: snapshot-id })
)

;; Get latest snapshot ID
(define-read-only (get-latest-snapshot-id)
  (ok (var-get snapshot-counter))
)

;; Check if provider is authorized
(define-read-only (is-provider-authorized (provider principal))
  (match (map-get? data-providers { provider: provider })
    provider-data (ok (get is-authorized provider-data))
    (ok false)
  )
)

;; Get provider details
(define-read-only (get-provider-info (provider principal))
  (map-get? data-providers { provider: provider })
)

;; Get sector performance history
(define-read-only (get-sector-history (sector-id uint) (timestamp uint))
  (map-get? sector-history { sector-id: sector-id, timestamp: timestamp })
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (ok (var-get is-paused))
)

;; Get contract admin
(define-read-only (get-contract-admin)
  (ok (var-get contract-admin))
)

;; Check if address is admin
(define-read-only (is-admin (address principal))
  (or 
    (is-eq address (var-get contract-admin))
    (default-to false (get authorized (map-get? administrators { admin: address })))
  )
)

;; Calculate weighted index from all active sectors
(define-read-only (calculate-current-index)
  (let
    (
      (total-secs (var-get total-sectors))
      (total-wgt (var-get total-weight))
    )
    (if (>= total-secs MIN_SECTORS_FOR_INDEX)
      (ok (var-get current-index-value))
      ERR_INSUFFICIENT_DATA
    )
  )
)

;; Public functions

;; Register a new sector
(define-public (register-sector 
  (name (string-ascii 50))
  (weight uint)
  )
  (let
    (
      (new-sector-id (+ (var-get total-sectors) u1))
    )
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (<= weight MAX_WEIGHT) ERR_INVALID_WEIGHT)
    (asserts! (is-none (map-get? sector-name-to-id { name: name })) ERR_SECTOR_ALREADY_EXISTS)
    
    ;; Create new sector
    (map-set sectors
      { sector-id: new-sector-id }
      {
        name: name,
        weight: weight,
        performance-score: u0,
        revenue-indicator: u0,
        growth-rate: u0,
        engagement-metric: u0,
        last-update: stacks-block-height,
        is-active: true,
        data-points: u0
      }
    )
    
    ;; Map name to ID
    (map-set sector-name-to-id
      { name: name }
      { sector-id: new-sector-id }
    )
    
    ;; Update totals
    (var-set total-sectors new-sector-id)
    (var-set total-weight (+ (var-get total-weight) weight))
    
    (ok new-sector-id)
  )
)

;; Update sector performance data
(define-public (update-sector-performance
  (sector-id uint)
  (performance-score uint)
  (revenue-indicator uint)
  (growth-rate uint)
  (engagement-metric uint)
  )
  (let
    (
      (sector (unwrap! (map-get? sectors { sector-id: sector-id }) ERR_SECTOR_NOT_FOUND))
      (provider-info (unwrap! (map-get? data-providers { provider: tx-sender }) ERR_PROVIDER_NOT_AUTHORIZED))
    )
    (asserts! (not (var-get is-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (get is-authorized provider-info) ERR_PROVIDER_NOT_AUTHORIZED)
    (asserts! (<= performance-score MAX_SCORE) ERR_INVALID_SCORE)
    (asserts! (get is-active sector) ERR_INVALID_PARAMETERS)
    
    ;; Update sector data
    (map-set sectors
      { sector-id: sector-id }
      (merge sector {
        performance-score: performance-score,
        revenue-indicator: revenue-indicator,
        growth-rate: growth-rate,
        engagement-metric: engagement-metric,
        last-update: stacks-block-height,
        data-points: (+ (get data-points sector) u1)
      })
    )
    
    ;; Store in history
    (map-set sector-history
      { sector-id: sector-id, timestamp: stacks-block-height }
      {
        performance-score: performance-score,
        revenue-indicator: revenue-indicator,
        growth-rate: growth-rate,
        engagement-metric: engagement-metric
      }
    )
    
    ;; Update provider stats
    (map-set data-providers
      { provider: tx-sender }
      (merge provider-info {
        submissions-count: (+ (get submissions-count provider-info) u1),
        last-submission: stacks-block-height
      })
    )
    
    ;; Recalculate index
    (try! (recalculate-index))
    
    (ok true)
  )
)

;; Recalculate the composite index value
(define-public (recalculate-index)
  (let
    (
      (total-secs (var-get total-sectors))
      (total-wgt (var-get total-weight))
    )
    (asserts! (>= total-secs MIN_SECTORS_FOR_INDEX) ERR_INSUFFICIENT_DATA)
    (asserts! (> total-wgt u0) ERR_INVALID_PARAMETERS)
    
    ;; Calculate weighted average of all active sectors
    (let
      (
        (index-value (fold calculate-sector-contribution 
          (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) 
          u0))
        (final-index (/ (* index-value MAX_SCORE) total-wgt))
      )
      (var-set current-index-value final-index)
      (var-set last-index-update stacks-block-height)
      
      ;; Create snapshot
      (let ((snapshot-id (unwrap-panic (create-snapshot final-index))))
        (ok final-index)
      )
    )
  )
)

;; Helper function for fold - calculate sector contribution to index
(define-private (calculate-sector-contribution (sector-id uint) (accumulator uint))
  (match (map-get? sectors { sector-id: sector-id })
    sector-data
      (if (get is-active sector-data)
        (+ accumulator (* (get performance-score sector-data) (get weight sector-data)))
        accumulator
      )
    accumulator
  )
)

;; Create an index snapshot
(define-private (create-snapshot (index-value uint))
  (let
    (
      (new-snapshot-id (+ (var-get snapshot-counter) u1))
    )
    (map-set index-snapshots
      { snapshot-id: new-snapshot-id }
      {
        index-value: index-value,
        timestamp: stacks-block-height,
        block-height: stacks-block-height,
        sectors-included: (var-get total-sectors),
        total-weight: (var-get total-weight)
      }
    )
    (var-set snapshot-counter new-snapshot-id)
    (ok new-snapshot-id)
  )
)

;; Update sector weight
(define-public (update-sector-weight (sector-id uint) (new-weight uint))
  (let
    (
      (sector (unwrap! (map-get? sectors { sector-id: sector-id }) ERR_SECTOR_NOT_FOUND))
      (old-weight (get weight sector))
    )
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (<= new-weight MAX_WEIGHT) ERR_INVALID_WEIGHT)
    
    ;; Update sector weight
    (map-set sectors
      { sector-id: sector-id }
      (merge sector { weight: new-weight })
    )
    
    ;; Update total weight
    (var-set total-weight (+ (- (var-get total-weight) old-weight) new-weight))
    
    (ok true)
  )
)

;; Toggle sector active status
(define-public (toggle-sector-status (sector-id uint))
  (let
    (
      (sector (unwrap! (map-get? sectors { sector-id: sector-id }) ERR_SECTOR_NOT_FOUND))
    )
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-paused)) ERR_CONTRACT_PAUSED)
    
    (map-set sectors
      { sector-id: sector-id }
      (merge sector { is-active: (not (get is-active sector)) })
    )
    
    (ok true)
  )
)

;; Authorize a new data provider
(define-public (authorize-provider 
  (provider principal)
  (sectors-authorized (list 10 uint))
  )
  (begin
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (is-none (map-get? data-providers { provider: provider })) ERR_PROVIDER_ALREADY_EXISTS)
    
    (map-set data-providers
      { provider: provider }
      {
        is-authorized: true,
        reputation-score: u5000,
        submissions-count: u0,
        last-submission: u0,
        sectors-authorized: sectors-authorized
      }
    )
    (ok true)
  )
)

;; Revoke provider authorization
(define-public (revoke-provider (provider principal))
  (let
    (
      (provider-info (unwrap! (map-get? data-providers { provider: provider }) ERR_PROVIDER_NOT_AUTHORIZED))
    )
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    
    (map-set data-providers
      { provider: provider }
      (merge provider-info { is-authorized: false })
    )
    (ok true)
  )
)

;; Update provider reputation
(define-public (update-provider-reputation (provider principal) (new-score uint))
  (let
    (
      (provider-info (unwrap! (map-get? data-providers { provider: provider }) ERR_PROVIDER_NOT_AUTHORIZED))
    )
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (asserts! (<= new-score MAX_SCORE) ERR_INVALID_SCORE)
    
    (map-set data-providers
      { provider: provider }
      (merge provider-info { reputation-score: new-score })
    )
    (ok true)
  )
)

;; Add administrator
(define-public (add-administrator (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (map-set administrators { admin: new-admin } { authorized: true })
    (ok true)
  )
)

;; Remove administrator
(define-public (remove-administrator (admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (map-set administrators { admin: admin } { authorized: false })
    (ok true)
  )
)

;; Pause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (var-set is-paused true)
    (ok true)
  )
)

;; Unpause contract
(define-public (unpause-contract)
  (begin
    (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
    (var-set is-paused false)
    (ok true)
  )
)

;; Transfer admin rights
(define-public (transfer-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

;; Bulk update multiple sectors (efficient for oracle updates)
(define-public (bulk-update-sectors
  (updates (list 10 {
    sector-id: uint,
    performance-score: uint,
    revenue-indicator: uint,
    growth-rate: uint,
    engagement-metric: uint
  }))
  )
  (begin
    (asserts! (not (var-get is-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (unwrap! (is-provider-authorized tx-sender) ERR_PROVIDER_NOT_AUTHORIZED) ERR_PROVIDER_NOT_AUTHORIZED)
    
    (map process-sector-update updates)
    (try! (recalculate-index))
    (ok true)
  )
)

;; Helper for bulk updates
(define-private (process-sector-update (update {
  sector-id: uint,
  performance-score: uint,
  revenue-indicator: uint,
  growth-rate: uint,
  engagement-metric: uint
}))
  (match (map-get? sectors { sector-id: (get sector-id update) })
    sector-data
      (begin
        (map-set sectors
          { sector-id: (get sector-id update) }
          (merge sector-data {
            performance-score: (get performance-score update),
            revenue-indicator: (get revenue-indicator update),
            growth-rate: (get growth-rate update),
            engagement-metric: (get engagement-metric update),
            last-update: stacks-block-height,
            data-points: (+ (get data-points sector-data) u1)
          })
        )
        true
      )
    false
  )
)

;; title: creative-index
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

