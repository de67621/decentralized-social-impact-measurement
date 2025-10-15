;; Social Impact Measurement Engine
;; Measures social and environmental impact outcomes with transparent reporting

(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u700))
(define-constant ERR_PROJECT_NOT_FOUND (err u701))
(define-constant ERR_INVALID_DATA (err u702))

(define-data-var next-project-id uint u1)
(define-data-var total-projects uint u0)

(define-map impact-projects 
  { project-id: uint }
  {
    organization: principal,
    name: (string-ascii 100),
    description: (string-ascii 300),
    impact-category: (string-ascii 50),
    target-beneficiaries: uint,
    funding-required: uint,
    impact-metrics: (string-ascii 200),
    verification-status: (string-ascii 20),
    created-block: uint,
    total-impact-score: uint,
    beneficiaries-reached: uint,
    active: bool
  }
)

(define-map impact-measurements 
  { project-id: uint, measurement-id: uint }
  {
    metric-type: (string-ascii 50),
    baseline-value: uint,
    current-value: uint,
    improvement-percentage: uint,
    measurement-date: uint,
    verification-method: (string-ascii 100),
    verified: bool,
    impact-score: uint
  }
)

(define-map organizations 
  { org-address: principal }
  {
    name: (string-ascii 100),
    mission: (string-ascii 200),
    focus-areas: (list 5 (string-ascii 50)),
    credibility-score: uint,
    total-projects: uint,
    verified: bool,
    registration-block: uint
  }
)

(define-private (calculate-impact-score (baseline uint) (current uint) (target uint))
  (let ((improvement (if (> current baseline) (- current baseline) u0)))
    (if (> target baseline)
      (/ (* improvement u100) (- target baseline))
      u0)
  )
)

(define-public (register-organization (name (string-ascii 100))
                                    (mission (string-ascii 200))
                                    (focus-areas (list 5 (string-ascii 50))))
  (begin
    (asserts! (> (len name) u0) ERR_INVALID_DATA)
    (map-set organizations 
      { org-address: tx-sender }
      {
        name: name,
        mission: mission,
        focus-areas: focus-areas,
        credibility-score: u50,
        total-projects: u0,
        verified: false,
        registration-block: block-height
      }
    )
    (ok true)
  )
)

(define-public (create-impact-project (name (string-ascii 100))
                                     (description (string-ascii 300))
                                     (impact-category (string-ascii 50))
                                     (target-beneficiaries uint)
                                     (funding-required uint)
                                     (impact-metrics (string-ascii 200)))
  (let ((project-id (var-get next-project-id)))
    (asserts! (is-some (map-get? organizations { org-address: tx-sender })) ERR_NOT_AUTHORIZED)
    (asserts! (and (> (len name) u0) (> target-beneficiaries u0)) ERR_INVALID_DATA)
    
    (map-set impact-projects 
      { project-id: project-id }
      {
        organization: tx-sender,
        name: name,
        description: description,
        impact-category: impact-category,
        target-beneficiaries: target-beneficiaries,
        funding-required: funding-required,
        impact-metrics: impact-metrics,
        verification-status: "pending",
        created-block: block-height,
        total-impact-score: u0,
        beneficiaries-reached: u0,
        active: true
      }
    )
    
    (var-set next-project-id (+ project-id u1))
    (var-set total-projects (+ (var-get total-projects) u1))
    
    (ok project-id)
  )
)

(define-public (submit-impact-measurement (project-id uint)
                                        (measurement-id uint)
                                        (metric-type (string-ascii 50))
                                        (baseline-value uint)
                                        (current-value uint)
                                        (target-value uint)
                                        (verification-method (string-ascii 100)))
  (let ((project-data (unwrap! (map-get? impact-projects { project-id: project-id }) ERR_PROJECT_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get organization project-data)) ERR_NOT_AUTHORIZED)
    
    (let ((impact-score (calculate-impact-score baseline-value current-value target-value))
          (improvement (if (> current-value baseline-value) 
                        (/ (* (- current-value baseline-value) u100) baseline-value)
                        u0)))
      
      (map-set impact-measurements 
        { project-id: project-id, measurement-id: measurement-id }
        {
          metric-type: metric-type,
          baseline-value: baseline-value,
          current-value: current-value,
          improvement-percentage: improvement,
          measurement-date: block-height,
          verification-method: verification-method,
          verified: false,
          impact-score: impact-score
        }
      )
      
      ;; Update project total impact score
      (map-set impact-projects 
        { project-id: project-id }
        (merge project-data { total-impact-score: (+ (get total-impact-score project-data) impact-score) })
      )
      
      (ok impact-score)
    )
  )
)

(define-public (verify-impact-measurement (project-id uint) (measurement-id uint))
  (let ((measurement-data (unwrap! (map-get? impact-measurements { project-id: project-id, measurement-id: measurement-id }) ERR_PROJECT_NOT_FOUND)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    (map-set impact-measurements 
      { project-id: project-id, measurement-id: measurement-id }
      (merge measurement-data { verified: true })
    )
    
    (ok true)
  )
)

(define-read-only (get-impact-project (project-id uint))
  (map-get? impact-projects { project-id: project-id })
)

(define-read-only (get-impact-measurement (project-id uint) (measurement-id uint))
  (map-get? impact-measurements { project-id: project-id, measurement-id: measurement-id })
)

(define-read-only (get-organization (org-address principal))
  (map-get? organizations { org-address: org-address })
)

(define-read-only (get-platform-stats)
  {
    total-projects: (var-get total-projects),
    next-project-id: (var-get next-project-id)
  }
)
