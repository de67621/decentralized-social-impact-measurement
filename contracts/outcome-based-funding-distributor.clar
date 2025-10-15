;; Outcome-Based Funding Distributor
;; Distributes funding based on verified social outcomes and impact metrics

(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u800))
(define-constant ERR_FUNDING_NOT_FOUND (err u801))
(define-constant ERR_INSUFFICIENT_FUNDS (err u802))
(define-constant ERR_INVALID_DATA (err u803))

(define-data-var next-funding-id uint u1)
(define-data-var total-funding-distributed uint u0)
(define-data-var platform-fee-percentage uint u5) ;; 5% platform fee

(define-map funding-contracts 
  { funding-id: uint }
  {
    funder: principal,
    project-id: uint,
    total-amount: uint,
    distributed-amount: uint,
    performance-thresholds: (list 5 uint),
    payout-amounts: (list 5 uint),
    current-performance: uint,
    contract-status: (string-ascii 20),
    created-block: uint,
    expiry-block: uint,
    milestones-achieved: uint
  }
)

(define-map funding-milestones 
  { funding-id: uint, milestone-id: uint }
  {
    description: (string-ascii 200),
    target-metric: (string-ascii 50),
    target-value: uint,
    achieved-value: uint,
    payout-amount: uint,
    verification-required: bool,
    achieved: bool,
    verified: bool,
    achievement-block: uint
  }
)

(define-map funders 
  { funder-address: principal }
  {
    name: (string-ascii 100),
    funding-focus: (list 3 (string-ascii 50)),
    total-committed: uint,
    total-distributed: uint,
    active-contracts: uint,
    reputation-score: uint,
    verified: bool
  }
)

(define-map performance-payments 
  { payment-id: uint }
  {
    funding-id: uint,
    project-id: uint,
    recipient: principal,
    amount: uint,
    performance-score: uint,
    metrics-verified: bool,
    payment-block: uint,
    payment-reason: (string-ascii 100)
  }
)

(define-private (calculate-performance-payout (performance-score uint) (total-amount uint))
  (if (>= performance-score u100)
    total-amount
    (/ (* total-amount performance-score) u100)
  )
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u100)
)

(define-public (register-funder (name (string-ascii 100))
                               (funding-focus (list 3 (string-ascii 50))))
  (begin
    (asserts! (> (len name) u0) ERR_INVALID_DATA)
    (map-set funders 
      { funder-address: tx-sender }
      {
        name: name,
        funding-focus: funding-focus,
        total-committed: u0,
        total-distributed: u0,
        active-contracts: u0,
        reputation-score: u50,
        verified: false
      }
    )
    (ok true)
  )
)

(define-public (create-funding-contract (project-id uint)
                                       (total-amount uint)
                                       (performance-thresholds (list 5 uint))
                                       (payout-amounts (list 5 uint))
                                       (duration-blocks uint))
  (let ((funding-id (var-get next-funding-id)))
    (asserts! (is-some (map-get? funders { funder-address: tx-sender })) ERR_NOT_AUTHORIZED)
    (asserts! (> total-amount u0) ERR_INVALID_DATA)
    
    (map-set funding-contracts 
      { funding-id: funding-id }
      {
        funder: tx-sender,
        project-id: project-id,
        total-amount: total-amount,
        distributed-amount: u0,
        performance-thresholds: performance-thresholds,
        payout-amounts: payout-amounts,
        current-performance: u0,
        contract-status: "active",
        created-block: block-height,
        expiry-block: (+ block-height duration-blocks),
        milestones-achieved: u0
      }
    )
    
    (var-set next-funding-id (+ funding-id u1))
    
    ;; Update funder stats
    (match (map-get? funders { funder-address: tx-sender })
      funder-data
        (map-set funders 
          { funder-address: tx-sender }
          (merge funder-data { 
            total-committed: (+ (get total-committed funder-data) total-amount),
            active-contracts: (+ (get active-contracts funder-data) u1)
          }))
      false
    )
    
    (ok funding-id)
  )
)

(define-public (create-milestone (funding-id uint)
                                (milestone-id uint)
                                (description (string-ascii 200))
                                (target-metric (string-ascii 50))
                                (target-value uint)
                                (payout-amount uint))
  (let ((funding-data (unwrap! (map-get? funding-contracts { funding-id: funding-id }) ERR_FUNDING_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get funder funding-data)) ERR_NOT_AUTHORIZED)
    
    (map-set funding-milestones 
      { funding-id: funding-id, milestone-id: milestone-id }
      {
        description: description,
        target-metric: target-metric,
        target-value: target-value,
        achieved-value: u0,
        payout-amount: payout-amount,
        verification-required: true,
        achieved: false,
        verified: false,
        achievement-block: u0
      }
    )
    
    (ok true)
  )
)

(define-public (report-milestone-achievement (funding-id uint)
                                           (milestone-id uint)
                                           (achieved-value uint))
  (let ((milestone-data (unwrap! (map-get? funding-milestones { funding-id: funding-id, milestone-id: milestone-id }) ERR_FUNDING_NOT_FOUND))
        (funding-data (unwrap! (map-get? funding-contracts { funding-id: funding-id }) ERR_FUNDING_NOT_FOUND)))
    
    ;; Only project organization can report achievements (simplified - would need cross-contract call)
    (asserts! (>= achieved-value (get target-value milestone-data)) ERR_INVALID_DATA)
    
    (map-set funding-milestones 
      { funding-id: funding-id, milestone-id: milestone-id }
      (merge milestone-data {
        achieved-value: achieved-value,
        achieved: true,
        achievement-block: block-height
      })
    )
    
    ;; Update funding contract milestone count
    (map-set funding-contracts 
      { funding-id: funding-id }
      (merge funding-data { milestones-achieved: (+ (get milestones-achieved funding-data) u1) })
    )
    
    (ok true)
  )
)

(define-public (verify-and-release-funding (funding-id uint)
                                          (milestone-id uint)
                                          (recipient principal))
  (let ((milestone-data (unwrap! (map-get? funding-milestones { funding-id: funding-id, milestone-id: milestone-id }) ERR_FUNDING_NOT_FOUND))
        (funding-data (unwrap! (map-get? funding-contracts { funding-id: funding-id }) ERR_FUNDING_NOT_FOUND)))
    
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER)
                  (is-eq tx-sender (get funder funding-data))) ERR_NOT_AUTHORIZED)
    (asserts! (get achieved milestone-data) ERR_INVALID_DATA)
    (asserts! (not (get verified milestone-data)) ERR_INVALID_DATA)
    
    (let ((payout-amount (get payout-amount milestone-data))
          (platform-fee (calculate-platform-fee payout-amount))
          (net-amount (- payout-amount platform-fee)))
      
      ;; Mark milestone as verified and paid
      (map-set funding-milestones 
        { funding-id: funding-id, milestone-id: milestone-id }
        (merge milestone-data { verified: true })
      )
      
      ;; Update funding contract distributed amount
      (map-set funding-contracts 
        { funding-id: funding-id }
        (merge funding-data { distributed-amount: (+ (get distributed-amount funding-data) payout-amount) })
      )
      
      ;; Update total funding distributed
      (var-set total-funding-distributed (+ (var-get total-funding-distributed) payout-amount))
      
      ;; Update funder stats
      (match (map-get? funders { funder-address: (get funder funding-data) })
        funder-profile
          (map-set funders 
            { funder-address: (get funder funding-data) }
            (merge funder-profile { total-distributed: (+ (get total-distributed funder-profile) payout-amount) }))
        false
      )
      
      (ok net-amount)
    )
  )
)

(define-public (calculate-performance-payment (funding-id uint) (performance-score uint))
  (let ((funding-data (unwrap! (map-get? funding-contracts { funding-id: funding-id }) ERR_FUNDING_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get funder funding-data)) ERR_NOT_AUTHORIZED)
    
    (let ((payout-amount (calculate-performance-payout performance-score (get total-amount funding-data))))
      (map-set funding-contracts 
        { funding-id: funding-id }
        (merge funding-data { current-performance: performance-score })
      )
      
      (ok payout-amount)
    )
  )
)

(define-read-only (get-funding-contract (funding-id uint))
  (map-get? funding-contracts { funding-id: funding-id })
)

(define-read-only (get-milestone (funding-id uint) (milestone-id uint))
  (map-get? funding-milestones { funding-id: funding-id, milestone-id: milestone-id })
)

(define-read-only (get-funder (funder-address principal))
  (map-get? funders { funder-address: funder-address })
)

(define-read-only (get-platform-stats)
  {
    total-funding-distributed: (var-get total-funding-distributed),
    platform-fee-percentage: (var-get platform-fee-percentage),
    next-funding-id: (var-get next-funding-id)
  }
)
