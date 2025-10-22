;; title: compliance-auditor
;; version: 1.0.0
;; summary: Audit digital content for accessibility compliance
;; description: Comprehensive accessibility compliance auditing system that evaluates
;;              digital content against WCAG standards and tracks compliance history

;; constants
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-PARAMS (err u400))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant WCAG-LEVEL-A u1)
(define-constant WCAG-LEVEL-AA u2)
(define-constant WCAG-LEVEL-AAA u3)
(define-constant MAX-AUDITS u1000)

;; data vars
(define-data-var next-audit-id uint u1)
(define-data-var total-audits uint u0)
(define-data-var admin principal 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)

;; data maps
(define-map audit-reports
  { audit-id: uint }
  {
    site-url: (string-ascii 200),
    auditor: principal,
    wcag-level: uint,
    compliance-score: uint,
    total-issues: uint,
    critical-issues: uint,
    major-issues: uint,
    minor-issues: uint,
    audit-date: uint,
    status: (string-ascii 20),
    certificate-issued: bool
  }
)

(define-map audit-details
  { audit-id: uint, issue-index: uint }
  {
    issue-type: (string-ascii 50),
    severity: (string-ascii 20),
    wcag-criterion: (string-ascii 20),
    description: (string-ascii 300),
    element-selector: (string-ascii 100),
    page-url: (string-ascii 200)
  }
)

(define-map site-audit-history
  { site-url: (string-ascii 200) }
  {
    total-audits: uint,
    latest-audit-id: uint,
    latest-score: uint,
    first-audit-date: uint,
    last-audit-date: uint,
    compliance-trend: (string-ascii 20)
  }
)

(define-map compliance-categories
  { category: (string-ascii 50) }
  {
    description: (string-ascii 200),
    wcag-principle: (string-ascii 20),
    total-checks: uint,
    critical-checks: uint
  }
)

(define-map auditor-stats
  { auditor: principal }
  {
    total-audits-conducted: uint,
    sites-audited: uint,
    avg-compliance-score: uint,
    certifications-issued: uint,
    last-audit-date: uint
  }
)

(define-map audit-certifications
  { audit-id: uint }
  {
    certification-level: uint,
    issue-date: uint,
    expiry-date: uint,
    certificate-hash: (string-ascii 64),
    is-valid: bool,
    notes: (optional (string-ascii 200))
  }
)

;; private functions
(define-private (is-admin (user principal))
  (is-eq user (var-get admin))
)

(define-private (is-valid-wcag-level (level uint))
  (and (>= level WCAG-LEVEL-A) (<= level WCAG-LEVEL-AAA))
)

(define-private (calculate-compliance-score (total-issues uint) (critical-issues uint) (major-issues uint) (minor-issues uint))
  (let (
    (critical-penalty (* critical-issues u10))
    (major-penalty (* major-issues u5))
    (minor-penalty (* minor-issues u2))
    (total-penalty (+ critical-penalty (+ major-penalty minor-penalty)))
    (base-score u100)
  )
    (if (> total-penalty base-score)
      u0
      (- base-score total-penalty)
    )
  )
)

(define-private (determine-compliance-status (score uint) (wcag-level uint))
  (if (>= score u90)
    "compliant"
    (if (>= score u70)
      "partially-compliant"
      "non-compliant"
    )
  )
)

(define-private (calculate-trend (current-score uint) (previous-score uint))
  (if (> current-score (+ previous-score u10))
    "improving"
    (if (< current-score (- previous-score u10))
      "declining"
      "stable"
    )
  )
)

(define-private (update-auditor-stats (auditor principal) (score uint) (certified bool))
  (let (
    (current-stats (default-to
      { total-audits-conducted: u0, sites-audited: u0, avg-compliance-score: u0, certifications-issued: u0, last-audit-date: u0 }
      (map-get? auditor-stats { auditor: auditor })
    ))
    (new-total-audits (+ (get total-audits-conducted current-stats) u1))
    (new-avg (/ (+ (* (get avg-compliance-score current-stats) (get total-audits-conducted current-stats)) score) new-total-audits))
    (new-certs (if certified (+ (get certifications-issued current-stats) u1) (get certifications-issued current-stats)))
  )
    (map-set auditor-stats { auditor: auditor }
      (merge current-stats {
        total-audits-conducted: new-total-audits,
        avg-compliance-score: new-avg,
        certifications-issued: new-certs,
        last-audit-date: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))
      })
    )
  )
)

;; public functions
(define-public (create-audit-report
    (site-url (string-ascii 200))
    (wcag-level uint)
    (total-issues uint)
    (critical-issues uint)
    (major-issues uint)
    (minor-issues uint))
  (begin
    (asserts! (> (len site-url) u0) ERR-INVALID-PARAMS)
    (asserts! (is-valid-wcag-level wcag-level) ERR-INVALID-PARAMS)
    (asserts! (< (var-get total-audits) MAX-AUDITS) ERR-INVALID-PARAMS)
    
    (let (
      (audit-id (var-get next-audit-id))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (compliance-score (calculate-compliance-score total-issues critical-issues major-issues minor-issues))
      (status (determine-compliance-status compliance-score wcag-level))
      (certified (>= compliance-score u90))
    )
      ;; Create audit report
      (map-set audit-reports
        { audit-id: audit-id }
        {
          site-url: site-url,
          auditor: tx-sender,
          wcag-level: wcag-level,
          compliance-score: compliance-score,
          total-issues: total-issues,
          critical-issues: critical-issues,
          major-issues: major-issues,
          minor-issues: minor-issues,
          audit-date: current-time,
          status: status,
          certificate-issued: certified
        }
      )
      
      ;; Update site audit history
      (let (
        (site-history (default-to
          { total-audits: u0, latest-audit-id: u0, latest-score: u0, first-audit-date: current-time, last-audit-date: u0, compliance-trend: "new" }
          (map-get? site-audit-history { site-url: site-url })
        ))
        (trend (if (> (get total-audits site-history) u0)
                 (calculate-trend compliance-score (get latest-score site-history))
                 "new"))
      )
        (map-set site-audit-history { site-url: site-url }
          (merge site-history {
            total-audits: (+ (get total-audits site-history) u1),
            latest-audit-id: audit-id,
            latest-score: compliance-score,
            last-audit-date: current-time,
            compliance-trend: trend
          })
        )
      )
      
      ;; Update auditor statistics
      (update-auditor-stats tx-sender compliance-score certified)
      
      ;; Increment counters
      (var-set next-audit-id (+ audit-id u1))
      (var-set total-audits (+ (var-get total-audits) u1))
      
      (ok audit-id)
    )
  )
)

(define-public (add-audit-issue
    (audit-id uint)
    (issue-index uint)
    (issue-type (string-ascii 50))
    (severity (string-ascii 20))
    (wcag-criterion (string-ascii 20))
    (description (string-ascii 300))
    (element-selector (string-ascii 100))
    (page-url (string-ascii 200)))
  (let (
    (audit (unwrap! (map-get? audit-reports { audit-id: audit-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get auditor audit) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (> (len issue-type) u0) ERR-INVALID-PARAMS)
    
    (map-set audit-details
      { audit-id: audit-id, issue-index: issue-index }
      {
        issue-type: issue-type,
        severity: severity,
        wcag-criterion: wcag-criterion,
        description: description,
        element-selector: element-selector,
        page-url: page-url
      }
    )
    (ok true)
  )
)

(define-public (issue-certification
    (audit-id uint)
    (expiry-days uint)
    (certificate-hash (string-ascii 64))
    (notes (optional (string-ascii 200))))
  (let (
    (audit (unwrap! (map-get? audit-reports { audit-id: audit-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get auditor audit) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (get certificate-issued audit) ERR-INVALID-PARAMS)
    (asserts! (>= (get compliance-score audit) u90) ERR-INVALID-PARAMS)
    
    (let (
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (expiry-time (+ current-time (* expiry-days u86400)))
    )
      (map-set audit-certifications
        { audit-id: audit-id }
        {
          certification-level: (get wcag-level audit),
          issue-date: current-time,
          expiry-date: expiry-time,
          certificate-hash: certificate-hash,
          is-valid: true,
          notes: notes
        }
      )
      (ok true)
    )
  )
)

(define-public (register-compliance-category
    (category (string-ascii 50))
    (description (string-ascii 200))
    (wcag-principle (string-ascii 20))
    (total-checks uint)
    (critical-checks uint))
  (begin
    (asserts! (> (len category) u0) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? compliance-categories { category: category })) ERR-ALREADY-EXISTS)
    
    (map-set compliance-categories
      { category: category }
      {
        description: description,
        wcag-principle: wcag-principle,
        total-checks: total-checks,
        critical-checks: critical-checks
      }
    )
    (ok true)
  )
)

(define-public (revoke-certification (audit-id uint))
  (let (
    (audit (unwrap! (map-get? audit-reports { audit-id: audit-id }) ERR-NOT-FOUND))
    (cert (unwrap! (map-get? audit-certifications { audit-id: audit-id }) ERR-NOT-FOUND))
  )
    (asserts! (or (is-eq (get auditor audit) tx-sender) (is-admin tx-sender)) ERR-UNAUTHORIZED)
    
    (map-set audit-certifications { audit-id: audit-id }
      (merge cert { is-valid: false })
    )
    (ok true)
  )
)

;; read only functions
(define-read-only (get-audit-report (audit-id uint))
  (map-get? audit-reports { audit-id: audit-id })
)

(define-read-only (get-audit-issue (audit-id uint) (issue-index uint))
  (map-get? audit-details { audit-id: audit-id, issue-index: issue-index })
)

(define-read-only (get-site-history (site-url (string-ascii 200)))
  (map-get? site-audit-history { site-url: site-url })
)

(define-read-only (get-compliance-category (category (string-ascii 50)))
  (map-get? compliance-categories { category: category })
)

(define-read-only (get-auditor-stats (auditor principal))
  (map-get? auditor-stats { auditor: auditor })
)

(define-read-only (get-certification (audit-id uint))
  (map-get? audit-certifications { audit-id: audit-id })
)

(define-read-only (get-total-audits)
  (var-get total-audits)
)

(define-read-only (get-audit-summary (audit-id uint))
  (match (map-get? audit-reports { audit-id: audit-id })
    audit
    (some {
      audit-id: audit-id,
      site-url: (get site-url audit),
      compliance-score: (get compliance-score audit),
      wcag-level: (get wcag-level audit),
      status: (get status audit),
      total-issues: (get total-issues audit),
      critical-issues: (get critical-issues audit),
      audit-date: (get audit-date audit),
      certified: (get certificate-issued audit)
    })
    none
  )
)

(define-read-only (verify-certification-valid (audit-id uint))
  (match (map-get? audit-certifications { audit-id: audit-id })
    cert
    (let (
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (is-expired (> current-time (get expiry-date cert)))
    )
      (some {
        is-valid: (and (get is-valid cert) (not is-expired)),
        expiry-date: (get expiry-date cert),
        certification-level: (get certification-level cert),
        status: (if (get is-valid cert)
                  (if is-expired "expired" "active")
                  "revoked")
      })
    )
    none
  )
)
