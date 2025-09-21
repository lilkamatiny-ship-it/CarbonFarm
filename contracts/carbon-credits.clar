;; carbon-credits
;; A comprehensive carbon farming credits system that manages carbon credit tokens,
;; farmer registration, credit issuance, and reward distribution for sustainable farming practices.

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED u100)
(define-constant ERR_INSUFFICIENT_BALANCE u101)
(define-constant ERR_INVALID_AMOUNT u102)
(define-constant ERR_FARMER_NOT_REGISTERED u103)
(define-constant ERR_FARM_ALREADY_REGISTERED u104)
(define-constant ERR_INVALID_ACTIVITY_TYPE u105)
(define-constant ERR_VERIFICATION_FAILED u106)
(define-constant ERR_INSUFFICIENT_CREDITS u107)
(define-constant ERR_TRANSFER_FAILED u108)

(define-constant ACTIVITY_COVER_CROPS u1)
(define-constant ACTIVITY_NO_TILL u2)
(define-constant ACTIVITY_ROTATIONAL_GRAZING u3)
(define-constant ACTIVITY_COMPOSTING u4)
(define-constant ACTIVITY_AGROFORESTRY u5)

(define-constant CREDITS_PER_ACRE_BASE u10)
(define-constant VERIFICATION_THRESHOLD u5)
(define-constant MAX_CREDITS_PER_ACTIVITY u1000)

;; data vars
(define-data-var total-credits uint u0)
(define-data-var total-farmers uint u0)
(define-data-var contract-active bool true)
(define-data-var verification-fee uint u1)
(define-data-var reward-pool uint u10000)

;; data maps
(define-map credit-balances principal uint)
(define-map farmer-profiles principal {
  name: (string-ascii 50),
  farm-size-acres: uint,
  registration-block: uint,
  total-activities: uint,
  verified-activities: uint,
  total-credits-earned: uint,
  last-activity-block: uint
})

(define-map farming-activities uint {
  farmer: principal,
  activity-type: uint,
  acres-involved: uint,
  credits-earned: uint,
  verified: bool,
  verification-block: uint,
  verifier: (optional principal),
  activity-date: uint
})

(define-map activity-counter principal uint)
(define-map verifier-status principal bool)
(define-map activity-multipliers uint uint)

;; public functions

;; Register a new farmer in the carbon credits system
(define-public (register-farmer (name (string-ascii 50)) (farm-size-acres uint))
  (let (
    (farmer tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (> farm-size-acres u0) (err ERR_INVALID_AMOUNT))
    (asserts! (is-none (map-get? farmer-profiles farmer)) (err ERR_FARM_ALREADY_REGISTERED))
    
    (map-set farmer-profiles farmer {
      name: name,
      farm-size-acres: farm-size-acres,
      registration-block: current-block,
      total-activities: u0,
      verified-activities: u0,
      total-credits-earned: u0,
      last-activity-block: current-block
    })
    
    (map-set credit-balances farmer u0)
    (map-set activity-counter farmer u0)
    (var-set total-farmers (+ (var-get total-farmers) u1))
    
    (print {event: "farmer-registered", farmer: farmer, name: name, farm-size: farm-size-acres})
    (ok true)
  )
)

;; Record a new farming activity
(define-public (record-activity (activity-type uint) (acres-involved uint))
  (let (
    (farmer tx-sender)
    (farmer-data (unwrap! (map-get? farmer-profiles farmer) (err ERR_FARMER_NOT_REGISTERED)))
    (activity-id (+ (default-to u0 (map-get? activity-counter farmer)) u1))
    (base-credits (* acres-involved CREDITS_PER_ACRE_BASE))
    (multiplier (default-to u10 (map-get? activity-multipliers activity-type)))
    (credits-earned (/ (* base-credits multiplier) u10))
  )
    (asserts! (var-get contract-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (is-valid-activity-type activity-type) (err ERR_INVALID_ACTIVITY_TYPE))
    (asserts! (> acres-involved u0) (err ERR_INVALID_AMOUNT))
    (asserts! (<= acres-involved (get farm-size-acres farmer-data)) (err ERR_INVALID_AMOUNT))
    (asserts! (<= credits-earned MAX_CREDITS_PER_ACTIVITY) (err ERR_INVALID_AMOUNT))
    
    (map-set farming-activities activity-id {
      farmer: farmer,
      activity-type: activity-type,
      acres-involved: acres-involved,
      credits-earned: credits-earned,
      verified: false,
      verification-block: u0,
      verifier: none,
      activity-date: stacks-block-height
    })
    
    (map-set activity-counter farmer activity-id)
    
    (map-set farmer-profiles farmer (merge farmer-data {
      total-activities: (+ (get total-activities farmer-data) u1),
      last-activity-block: stacks-block-height
    }))
    
    (print {event: "activity-recorded", farmer: farmer, activity-id: activity-id, 
           activity-type: activity-type, acres: acres-involved, potential-credits: credits-earned})
    (ok activity-id)
  )
)

;; Verify a farming activity and award credits
(define-public (verify-activity (activity-id uint) (approved bool))
  (let (
    (verifier tx-sender)
    (activity-data (unwrap! (map-get? farming-activities activity-id) (err ERR_INVALID_AMOUNT)))
    (farmer (get farmer activity-data))
    (farmer-data (unwrap! (map-get? farmer-profiles farmer) (err ERR_FARMER_NOT_REGISTERED)))
    (credits-earned (get credits-earned activity-data))
  )
    (asserts! (var-get contract-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (default-to false (map-get? verifier-status verifier)) (err ERR_NOT_AUTHORIZED))
    (asserts! (not (get verified activity-data)) (err ERR_VERIFICATION_FAILED))
    
    (if approved
      (begin
        ;; Award credits to farmer
        (map-set credit-balances farmer 
          (+ (default-to u0 (map-get? credit-balances farmer)) credits-earned))
        
        ;; Update activity as verified
        (map-set farming-activities activity-id (merge activity-data {
          verified: true,
          verification-block: stacks-block-height,
          verifier: (some verifier)
        }))
        
        ;; Update farmer profile
        (map-set farmer-profiles farmer (merge farmer-data {
          verified-activities: (+ (get verified-activities farmer-data) u1),
          total-credits-earned: (+ (get total-credits-earned farmer-data) credits-earned)
        }))
        
        ;; Update global totals
        (var-set total-credits (+ (var-get total-credits) credits-earned))
        
        (print {event: "activity-verified", activity-id: activity-id, farmer: farmer, 
               verifier: verifier, credits-awarded: credits-earned})
        true
      )
      (begin
        ;; Mark activity as verified but rejected
        (map-set farming-activities activity-id (merge activity-data {
          verified: true,
          verification-block: stacks-block-height,
          verifier: (some verifier)
        }))
        
        (print {event: "activity-rejected", activity-id: activity-id, farmer: farmer, verifier: verifier})
        false
      )
    )
    
    (ok approved)
  )
)

;; Transfer credits between farmers
(define-public (transfer-credits (recipient principal) (amount uint))
  (let (
    (sender tx-sender)
    (sender-balance (default-to u0 (map-get? credit-balances sender)))
    (recipient-balance (default-to u0 (map-get? credit-balances recipient)))
  )
    (asserts! (var-get contract-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (> amount u0) (err ERR_INVALID_AMOUNT))
    (asserts! (>= sender-balance amount) (err ERR_INSUFFICIENT_CREDITS))
    
    (map-set credit-balances sender (- sender-balance amount))
    (map-set credit-balances recipient (+ recipient-balance amount))
    
    (print {event: "credits-transferred", from: sender, to: recipient, amount: amount})
    (ok true)
  )
)

;; Burn credits (remove from circulation)
(define-public (burn-credits (amount uint))
  (let (
    (burner tx-sender)
    (burner-balance (default-to u0 (map-get? credit-balances burner)))
  )
    (asserts! (var-get contract-active) (err ERR_NOT_AUTHORIZED))
    (asserts! (> amount u0) (err ERR_INVALID_AMOUNT))
    (asserts! (>= burner-balance amount) (err ERR_INSUFFICIENT_CREDITS))
    
    (map-set credit-balances burner (- burner-balance amount))
    (var-set total-credits (- (var-get total-credits) amount))
    
    (print {event: "credits-burned", burner: burner, amount: amount})
    (ok true)
  )
)

;; Admin function to add verifiers
(define-public (add-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
    (map-set verifier-status verifier true)
    (print {event: "verifier-added", verifier: verifier})
    (ok true)
  )
)

;; Admin function to set activity multipliers
(define-public (set-activity-multiplier (activity-type uint) (multiplier uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
    (asserts! (is-valid-activity-type activity-type) (err ERR_INVALID_ACTIVITY_TYPE))
    (asserts! (and (>= multiplier u1) (<= multiplier u50)) (err ERR_INVALID_AMOUNT))
    (map-set activity-multipliers activity-type multiplier)
    (print {event: "multiplier-updated", activity-type: activity-type, multiplier: multiplier})
    (ok true)
  )
)

;; read only functions

;; Get farmer profile information
(define-read-only (get-farmer-profile (farmer principal))
  (map-get? farmer-profiles farmer)
)

;; Get credit balance for a farmer
(define-read-only (get-credit-balance (farmer principal))
  (default-to u0 (map-get? credit-balances farmer))
)

;; Get activity details
(define-read-only (get-activity (activity-id uint))
  (map-get? farming-activities activity-id)
)

;; Get total system statistics
(define-read-only (get-system-stats)
  {
    total-credits: (var-get total-credits),
    total-farmers: (var-get total-farmers),
    reward-pool: (var-get reward-pool),
    contract-active: (var-get contract-active)
  }
)

;; Check if user is a verifier
(define-read-only (is-verifier (user principal))
  (default-to false (map-get? verifier-status user))
)

;; Get activity multiplier
(define-read-only (get-activity-multiplier (activity-type uint))
  (default-to u10 (map-get? activity-multipliers activity-type))
)

;; Calculate potential credits for an activity
(define-read-only (calculate-credits (activity-type uint) (acres uint))
  (let (
    (base-credits (* acres CREDITS_PER_ACRE_BASE))
    (multiplier (get-activity-multiplier activity-type))
  )
    (/ (* base-credits multiplier) u10)
  )
)

;; private functions

;; Validate activity type
(define-private (is-valid-activity-type (activity-type uint))
  (or 
    (is-eq activity-type ACTIVITY_COVER_CROPS)
    (is-eq activity-type ACTIVITY_NO_TILL)
    (is-eq activity-type ACTIVITY_ROTATIONAL_GRAZING)
    (is-eq activity-type ACTIVITY_COMPOSTING)
    (is-eq activity-type ACTIVITY_AGROFORESTRY)
  )
)

