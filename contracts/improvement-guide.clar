;; title: improvement-guide
;; version: 1.0.0
;; summary: Provide specific recommendations for accessibility improvements
;; description: Generates targeted recommendations and tracks implementation progress
;;              for accessibility improvements based on audit findings

;; constants
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-PARAMS (err u400))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant PRIORITY-CRITICAL u1)
(define-constant PRIORITY-HIGH u2)
(define-constant PRIORITY-MEDIUM u3)
(define-constant PRIORITY-LOW u4)
(define-constant MAX-RECOMMENDATIONS u500)

;; data vars
(define-data-var next-recommendation-id uint u1)
(define-data-var total-recommendations uint u0)
(define-data-var admin principal 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)

;; data maps
(define-map improvement-recommendations
  { recommendation-id: uint }
  {
    audit-id: uint,
    issue-type: (string-ascii 50),
    priority: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    solution: (string-ascii 500),
    wcag-guideline: (string-ascii 50),
    impact-level: (string-ascii 20),
    effort-estimate: uint,
    created-at: uint,
    status: (string-ascii 20)
  }
)

(define-map implementation-progress
  { recommendation-id: uint }
  {
    implementer: principal,
    started-at: uint,
    completed-at: (optional uint),
    verification-status: (string-ascii 20),
    notes: (optional (string-ascii 300)),
    before-score: uint,
    after-score: uint
  }
)

(define-map improvement-templates
  { issue-type: (string-ascii 50) }
  {
    template-title: (string-ascii 100),
    general-solution: (string-ascii 500),
    code-example: (string-ascii 500),
    resources: (string-ascii 200),
    typical-effort: uint,
    success-rate: uint
  }
)

(define-map site-improvement-tracking
  { site-url: (string-ascii 200) }
  {
    total-recommendations: uint,
    completed-fixes: uint,
    in-progress-fixes: uint,
    pending-fixes: uint,
    improvement-score: uint,
    last-updated: uint
  }
)

(define-map user-implementation-stats
  { user: principal }
  {
    total-implementations: uint,
    successful-fixes: uint,
    avg-completion-time: uint,
    current-active: uint,
    total-impact-score: uint
  }
)

;; private functions
(define-private (is-admin (user principal))
  (is-eq user (var-get admin))
)

(define-private (is-valid-priority (priority uint))
  (and (>= priority PRIORITY-CRITICAL) (<= priority PRIORITY-LOW))
)

(define-private (calculate-impact-score (priority uint) (effort uint))
  (let (
    (priority-weight (if (is-eq priority PRIORITY-CRITICAL) u40
                       (if (is-eq priority PRIORITY-HIGH) u30
                         (if (is-eq priority PRIORITY-MEDIUM) u20 u10))))
    (effort-factor (if (< effort u3) u30
                     (if (< effort u7) u20 u10)))
  )
    (+ priority-weight effort-factor)
  )
)

(define-private (update-site-tracking (site-url (string-ascii 200)) (status (string-ascii 20)))
  (let (
    (current-tracking (default-to
      { total-recommendations: u0, completed-fixes: u0, in-progress-fixes: u0, pending-fixes: u0, improvement-score: u0, last-updated: u0 }
      (map-get? site-improvement-tracking { site-url: site-url })
    ))
  )
    (map-set site-improvement-tracking { site-url: site-url }
      (merge current-tracking {
        total-recommendations: (+ (get total-recommendations current-tracking) u1),
        pending-fixes: (if (is-eq status "pending") (+ (get pending-fixes current-tracking) u1) (get pending-fixes current-tracking)),
        last-updated: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))
      })
    )
  )
)

;; public functions
(define-public (create-recommendation
    (audit-id uint)
    (issue-type (string-ascii 50))
    (priority uint)
    (title (string-ascii 100))
    (description (string-ascii 500))
    (solution (string-ascii 500))
    (wcag-guideline (string-ascii 50))
    (impact-level (string-ascii 20))
    (effort-estimate uint))
  (begin
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (asserts! (is-valid-priority priority) ERR-INVALID-PARAMS)
    (asserts! (< (var-get total-recommendations) MAX-RECOMMENDATIONS) ERR-INVALID-PARAMS)
    
    (let (
      (recommendation-id (var-get next-recommendation-id))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
      (map-set improvement-recommendations
        { recommendation-id: recommendation-id }
        {
          audit-id: audit-id,
          issue-type: issue-type,
          priority: priority,
          title: title,
          description: description,
          solution: solution,
          wcag-guideline: wcag-guideline,
          impact-level: impact-level,
          effort-estimate: effort-estimate,
          created-at: current-time,
          status: "pending"
        }
      )
      
      (var-set next-recommendation-id (+ recommendation-id u1))
      (var-set total-recommendations (+ (var-get total-recommendations) u1))
      (ok recommendation-id)
    )
  )
)

(define-public (start-implementation (recommendation-id uint) (before-score uint))
  (let (
    (recommendation (unwrap! (map-get? improvement-recommendations { recommendation-id: recommendation-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get status recommendation) "pending") ERR-INVALID-PARAMS)
    
    (map-set improvement-recommendations { recommendation-id: recommendation-id }
      (merge recommendation { status: "in-progress" })
    )
    
    (map-set implementation-progress
      { recommendation-id: recommendation-id }
      {
        implementer: tx-sender,
        started-at: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))),
        completed-at: none,
        verification-status: "implementing",
        notes: none,
        before-score: before-score,
        after-score: u0
      }
    )
    (ok true)
  )
)

(define-public (complete-implementation (recommendation-id uint) (after-score uint) (notes (optional (string-ascii 300))))
  (let (
    (recommendation (unwrap! (map-get? improvement-recommendations { recommendation-id: recommendation-id }) ERR-NOT-FOUND))
    (progress (unwrap! (map-get? implementation-progress { recommendation-id: recommendation-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get implementer progress) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status recommendation) "in-progress") ERR-INVALID-PARAMS)
    
    (map-set improvement-recommendations { recommendation-id: recommendation-id }
      (merge recommendation { status: "completed" })
    )
    
    (map-set implementation-progress { recommendation-id: recommendation-id }
      (merge progress {
        completed-at: (some (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))),
        verification-status: "completed",
        notes: notes,
        after-score: after-score
      })
    )
    (ok true)
  )
)

(define-public (register-improvement-template
    (issue-type (string-ascii 50))
    (template-title (string-ascii 100))
    (general-solution (string-ascii 500))
    (code-example (string-ascii 500))
    (resources (string-ascii 200))
    (typical-effort uint))
  (begin
    (asserts! (> (len issue-type) u0) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? improvement-templates { issue-type: issue-type })) ERR-ALREADY-EXISTS)
    
    (map-set improvement-templates
      { issue-type: issue-type }
      {
        template-title: template-title,
        general-solution: general-solution,
        code-example: code-example,
        resources: resources,
        typical-effort: typical-effort,
        success-rate: u0
      }
    )
    (ok true)
  )
)

(define-public (verify-fix (recommendation-id uint) (verification-notes (string-ascii 300)))
  (let (
    (recommendation (unwrap! (map-get? improvement-recommendations { recommendation-id: recommendation-id }) ERR-NOT-FOUND))
    (progress (unwrap! (map-get? implementation-progress { recommendation-id: recommendation-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get status recommendation) "completed") ERR-INVALID-PARAMS)
    
    (map-set implementation-progress { recommendation-id: recommendation-id }
      (merge progress {
        verification-status: "verified",
        notes: (some verification-notes)
      })
    )
    (ok true)
  )
)

;; read only functions
(define-read-only (get-recommendation (recommendation-id uint))
  (map-get? improvement-recommendations { recommendation-id: recommendation-id })
)

(define-read-only (get-implementation-progress (recommendation-id uint))
  (map-get? implementation-progress { recommendation-id: recommendation-id })
)

(define-read-only (get-improvement-template (issue-type (string-ascii 50)))
  (map-get? improvement-templates { issue-type: issue-type })
)

(define-read-only (get-site-improvement-tracking (site-url (string-ascii 200)))
  (map-get? site-improvement-tracking { site-url: site-url })
)

(define-read-only (get-user-implementation-stats (user principal))
  (map-get? user-implementation-stats { user: user })
)

(define-read-only (get-total-recommendations)
  (var-get total-recommendations)
)

(define-read-only (get-recommendation-details (recommendation-id uint))
  (match (map-get? improvement-recommendations { recommendation-id: recommendation-id })
    rec
    (let (
      (progress (map-get? implementation-progress { recommendation-id: recommendation-id }))
      (impact (calculate-impact-score (get priority rec) (get effort-estimate rec)))
    )
      (some {
        recommendation-id: recommendation-id,
        title: (get title rec),
        priority: (get priority rec),
        status: (get status rec),
        wcag-guideline: (get wcag-guideline rec),
        impact-score: impact,
        effort-estimate: (get effort-estimate rec),
        has-progress: (is-some progress)
      })
    )
    none
  )
)

(define-read-only (calculate-improvement-roi (recommendation-id uint))
  (match (map-get? improvement-recommendations { recommendation-id: recommendation-id })
    rec
    (match (map-get? implementation-progress { recommendation-id: recommendation-id })
      progress
      (let (
        (score-improvement (- (get after-score progress) (get before-score progress)))
        (effort (get effort-estimate rec))
        (roi (if (> effort u0) (/ (* score-improvement u100) effort) u0))
      )
        (some {
          score-improvement: score-improvement,
          effort-spent: effort,
          roi-percentage: roi,
          priority: (get priority rec),
          status: (get verification-status progress)
        })
      )
      none
    )
    none
  )
)
