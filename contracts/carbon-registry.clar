;; carbon-registry
;; A comprehensive registry system for managing farm registrations, land verification,
;; carbon measurement tracking, and audit trails for the carbon farming ecosystem.

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED u200)
(define-constant ERR_INVALID_COORDINATES u201)
(define-constant ERR_FARM_NOT_FOUND u202)
(define-constant ERR_FARM_ALREADY_EXISTS u203)
(define-constant ERR_INVALID_MEASUREMENT u204)
(define-constant ERR_MEASUREMENT_NOT_FOUND u205)
(define-constant ERR_INVALID_TIME_RANGE u206)
(define-constant ERR_INSUFFICIENT_PERMISSIONS u207)
(define-constant ERR_INVALID_AUDIT_DATA u208)
(define-constant ERR_AUDIT_TRAIL_LOCKED u209)

(define-constant MEASUREMENT_SOIL_CARBON u1)
(define-constant MEASUREMENT_BIOMASS u2)
(define-constant MEASUREMENT_WATER_QUALITY u3)
(define-constant MEASUREMENT_BIODIVERSITY u4)
(define-constant MEASUREMENT_EROSION_CONTROL u5)

(define-constant MIN_FARM_SIZE u1)
(define-constant MAX_FARM_SIZE u10000)
(define-constant AUDIT_RETENTION_BLOCKS u52560) ;; ~1 year in blocks

;; data vars
(define-data-var total-registered-farms uint u0)
(define-data-var total-land-area uint u0)
(define-data-var registry-active bool true)
(define-data-var measurement-counter uint u0)
(define-data-var audit-counter uint u0)
(define-data-var verification-threshold uint u3)

;; data maps
(define-map farm-registry principal {
  farm-id: uint,
  farm-name: (string-ascii 100),
  latitude: int,
  longitude: int,
  total-acres: uint,
  registration-date: uint,
  last-verification: uint,
  verification-status: (string-ascii 20),
  land-use-type: (string-ascii 50),
  certification-level: uint,
  contact-info: (string-ascii 100)
})

(define-map farm-measurements uint {
  farm-owner: principal,
  measurement-type: uint,
  measurement-value: uint,
  measurement-unit: (string-ascii 20),
  measurement-date: uint,
  verifier: (optional principal),
  verification-status: bool,
  equipment-used: (string-ascii 50),
  notes: (string-ascii 200)
})

(define-map farm-land-parcels principal {
  total-parcels: uint,
  active-parcels: uint,
  fallow-parcels: uint,
  conservation-parcels: uint,
  soil-type-distribution: (string-ascii 100)
})

(define-map carbon-baseline principal {
  initial-soil-carbon: uint,
  baseline-date: uint,
  baseline-verifier: principal,
  measurement-method: (string-ascii 50),
  sampling-points: uint,
  annual-target: uint
})

(define-map audit-trail uint {
  farm-owner: principal,
  action-type: (string-ascii 50),
  action-description: (string-ascii 200),
  timestamp: uint,
  actor: principal,
  data-hash: (buff 32),
  verification-required: bool
})

(define-map farm-counter uint uint)
(define-map inspector-status principal bool)
(define-map seasonal-data principal {
  spring-activities: uint,
  summer-activities: uint,
  fall-activities: uint,
  winter-activities: uint
})

;; public functions

;; Register a new farm in the carbon registry
(define-public (register-farm 
    (farm-name (string-ascii 100))
    (latitude int)
    (longitude int)
    (total-acres uint)
    (land-use-type (string-ascii 50))
    (contact-info (string-ascii 100))
  )
  (let (
    (farm-owner tx-sender)
    (farm-id (+ (var-get total-registered-farms) u1))
    (current-block stacks-block-height)
  )
    (asserts! (var-get registry-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (is-none (map-get? farm-registry farm-owner)) (err ERR_FARM_ALREADY_EXISTS))
    (asserts! (is-valid-coordinates latitude longitude) (err ERR_INVALID_COORDINATES))
    (asserts! (and (>= total-acres MIN_FARM_SIZE) (<= total-acres MAX_FARM_SIZE)) (err ERR_INVALID_MEASUREMENT))
    
    ;; Register the farm
    (map-set farm-registry farm-owner {
      farm-id: farm-id,
      farm-name: farm-name,
      latitude: latitude,
      longitude: longitude,
      total-acres: total-acres,
      registration-date: current-block,
      last-verification: current-block,
      verification-status: "pending",
      land-use-type: land-use-type,
      certification-level: u0,
      contact-info: contact-info
    })
    
    ;; Initialize land parcels
    (map-set farm-land-parcels farm-owner {
      total-parcels: u1,
      active-parcels: u1,
      fallow-parcels: u0,
      conservation-parcels: u0,
      soil-type-distribution: "mixed"
    })
    
    ;; Initialize seasonal tracking
    (map-set seasonal-data farm-owner {
      spring-activities: u0,
      summer-activities: u0,
      fall-activities: u0,
      winter-activities: u0
    })
    
    ;; Update global counters
    (var-set total-registered-farms (+ (var-get total-registered-farms) u1))
    (var-set total-land-area (+ (var-get total-land-area) total-acres))
    
    ;; Create audit trail entry
    (unwrap! (create-audit-entry farm-owner "farm-registration" 
      (concat "Farm registered: " farm-name) false) (err ERR_INVALID_AUDIT_DATA))
    
    (print {event: "farm-registered", farm-owner: farm-owner, farm-id: farm-id, 
           farm-name: farm-name, total-acres: total-acres})
    (ok farm-id)
  )
)

;; Record environmental measurements for a farm
(define-public (record-measurement 
    (measurement-type uint)
    (measurement-value uint)
    (measurement-unit (string-ascii 20))
    (equipment-used (string-ascii 50))
    (notes (string-ascii 200))
  )
  (let (
    (farm-owner tx-sender)
    (measurement-id (+ (var-get measurement-counter) u1))
    (current-block stacks-block-height)
  )
    (asserts! (var-get registry-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (is-some (map-get? farm-registry farm-owner)) (err ERR_FARM_NOT_FOUND))
    (asserts! (is-valid-measurement-type measurement-type) (err ERR_INVALID_MEASUREMENT))
    (asserts! (> measurement-value u0) (err ERR_INVALID_MEASUREMENT))
    
    (map-set farm-measurements measurement-id {
      farm-owner: farm-owner,
      measurement-type: measurement-type,
      measurement-value: measurement-value,
      measurement-unit: measurement-unit,
      measurement-date: current-block,
      verifier: none,
      verification-status: false,
      equipment-used: equipment-used,
      notes: notes
    })
    
    (var-set measurement-counter measurement-id)
    
    ;; Create audit trail entry
    (unwrap! (create-audit-entry farm-owner "measurement-recorded" 
      (concat "Recorded " measurement-unit) true) (err ERR_INVALID_AUDIT_DATA))
    
    (print {event: "measurement-recorded", farm-owner: farm-owner, 
           measurement-id: measurement-id, measurement-type: measurement-type, value: measurement-value})
    (ok measurement-id)
  )
)

;; Verify a measurement (inspector function)
(define-public (verify-measurement (measurement-id uint) (approved bool))
  (let (
    (inspector tx-sender)
    (measurement-data (unwrap! (map-get? farm-measurements measurement-id) (err ERR_MEASUREMENT_NOT_FOUND)))
    (farm-owner (get farm-owner measurement-data))
  )
    (asserts! (var-get registry-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (default-to false (map-get? inspector-status inspector)) (err ERR_INSUFFICIENT_PERMISSIONS))
    (asserts! (not (get verification-status measurement-data)) (err ERR_INVALID_MEASUREMENT))
    
    (map-set farm-measurements measurement-id (merge measurement-data {
      verifier: (some inspector),
      verification-status: approved
    }))
    
    ;; Update farm verification status if needed
    (if approved
      (try! (update-farm-verification-status farm-owner))
      true
    )
    
    ;; Create audit trail entry
    (unwrap! (create-audit-entry farm-owner "measurement-verified" 
      (if approved "Measurement approved" "Measurement rejected") false) (err ERR_INVALID_AUDIT_DATA))
    
    (print {event: "measurement-verified", measurement-id: measurement-id, 
           inspector: inspector, approved: approved})
    (ok approved)
  )
)

;; Establish carbon baseline for a farm
(define-public (set-carbon-baseline 
    (initial-soil-carbon uint)
    (measurement-method (string-ascii 50))
    (sampling-points uint)
    (annual-target uint)
  )
  (let (
    (farm-owner tx-sender)
    (verifier tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (var-get registry-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (is-some (map-get? farm-registry farm-owner)) (err ERR_FARM_NOT_FOUND))
    (asserts! (> initial-soil-carbon u0) (err ERR_INVALID_MEASUREMENT))
    (asserts! (> sampling-points u0) (err ERR_INVALID_MEASUREMENT))
    
    (map-set carbon-baseline farm-owner {
      initial-soil-carbon: initial-soil-carbon,
      baseline-date: current-block,
      baseline-verifier: verifier,
      measurement-method: measurement-method,
      sampling-points: sampling-points,
      annual-target: annual-target
    })
    
    ;; Create audit trail entry
    (unwrap! (create-audit-entry farm-owner "baseline-established" 
      "Carbon baseline measurement established" true) (err ERR_INVALID_AUDIT_DATA))
    
    (print {event: "baseline-established", farm-owner: farm-owner, 
           initial-carbon: initial-soil-carbon, target: annual-target})
    (ok true)
  )
)

;; Update land parcel information
(define-public (update-land-parcels 
    (total-parcels uint)
    (active-parcels uint)
    (fallow-parcels uint)
    (conservation-parcels uint)
    (soil-type-distribution (string-ascii 100))
  )
  (let (
    (farm-owner tx-sender)
  )
    (asserts! (var-get registry-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (is-some (map-get? farm-registry farm-owner)) (err ERR_FARM_NOT_FOUND))
    (asserts! (>= total-parcels (+ active-parcels (+ fallow-parcels conservation-parcels))) 
      (err ERR_INVALID_MEASUREMENT))
    
    (map-set farm-land-parcels farm-owner {
      total-parcels: total-parcels,
      active-parcels: active-parcels,
      fallow-parcels: fallow-parcels,
      conservation-parcels: conservation-parcels,
      soil-type-distribution: soil-type-distribution
    })
    
    ;; Create audit trail entry
    (unwrap! (create-audit-entry farm-owner "parcels-updated" 
      "Land parcel information updated" false) (err ERR_INVALID_AUDIT_DATA))
    
    (print {event: "parcels-updated", farm-owner: farm-owner, total: total-parcels})
    (ok true)
  )
)

;; Admin function to add inspectors
(define-public (add-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
    (map-set inspector-status inspector true)
    (print {event: "inspector-added", inspector: inspector})
    (ok true)
  )
)

;; read only functions

;; Get farm registry information
(define-read-only (get-farm-info (farm-owner principal))
  (map-get? farm-registry farm-owner)
)

;; Get measurement details
(define-read-only (get-measurement (measurement-id uint))
  (map-get? farm-measurements measurement-id)
)

;; Get carbon baseline information
(define-read-only (get-carbon-baseline (farm-owner principal))
  (map-get? carbon-baseline farm-owner)
)

;; Get land parcel information
(define-read-only (get-land-parcels (farm-owner principal))
  (map-get? farm-land-parcels farm-owner)
)

;; Get audit trail entry
(define-read-only (get-audit-entry (audit-id uint))
  (map-get? audit-trail audit-id)
)

;; Get registry statistics
(define-read-only (get-registry-stats)
  {
    total-farms: (var-get total-registered-farms),
    total-land-area: (var-get total-land-area),
    total-measurements: (var-get measurement-counter),
    audit-entries: (var-get audit-counter),
    registry-active: (var-get registry-active)
  }
)

;; Check if user is an inspector
(define-read-only (is-inspector (user principal))
  (default-to false (map-get? inspector-status user))
)

;; Get seasonal activity summary
(define-read-only (get-seasonal-data (farm-owner principal))
  (map-get? seasonal-data farm-owner)
)

;; private functions

;; Create audit trail entry
(define-private (create-audit-entry 
    (farm-owner principal)
    (action-type (string-ascii 50))
    (description (string-ascii 200))
    (verification-required bool)
  )
  (let (
    (audit-id (+ (var-get audit-counter) u1))
    (current-block stacks-block-height)
    (data-hash (sha256 (unwrap-panic (to-consensus-buff? (unwrap-panic (as-max-len? (concat action-type description) u250))))))
  )
    (map-set audit-trail audit-id {
      farm-owner: farm-owner,
      action-type: action-type,
      action-description: description,
      timestamp: current-block,
      actor: tx-sender,
      data-hash: data-hash,
      verification-required: verification-required
    })
    
    (var-set audit-counter audit-id)
    (ok audit-id)
  )
)

;; Validate coordinates
(define-private (is-valid-coordinates (latitude int) (longitude int))
  (and 
    (and (>= latitude -90000000) (<= latitude 90000000)) ;; Latitude range in micro-degrees
    (and (>= longitude -180000000) (<= longitude 180000000)) ;; Longitude range in micro-degrees
  )
)

;; Validate measurement type
(define-private (is-valid-measurement-type (measurement-type uint))
  (or 
    (is-eq measurement-type MEASUREMENT_SOIL_CARBON)
    (is-eq measurement-type MEASUREMENT_BIOMASS)
    (is-eq measurement-type MEASUREMENT_WATER_QUALITY)
    (is-eq measurement-type MEASUREMENT_BIODIVERSITY)
    (is-eq measurement-type MEASUREMENT_EROSION_CONTROL)
  )
)

;; Update farm verification status based on measurements
(define-private (update-farm-verification-status (farm-owner principal))
  (let (
    (farm-data (unwrap! (map-get? farm-registry farm-owner) (err ERR_FARM_NOT_FOUND)))
  )
    (map-set farm-registry farm-owner (merge farm-data {
      last-verification: stacks-block-height,
      verification-status: "verified",
      certification-level: (+ (get certification-level farm-data) u1)
    }))
    (ok true)
  )
)

