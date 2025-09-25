;; SecureStack - Comprehensive Security Analysis Platform
;; A decentralized security analysis platform for Clarity smart contracts

;; Constants
(define-constant PLATFORM_OWNER tx-sender)
(define-constant ERR_ACCESS_DENIED (err u200))
(define-constant ERR_ANALYSIS_NOT_FOUND (err u201))
(define-constant ERR_AUDITOR_EXISTS (err u202))
(define-constant ERR_INVALID_AUDITOR (err u203))
(define-constant ERR_INSUFFICIENT_PAYMENT (err u204))

;; Data Variables
(define-data-var analysis-counter uint u0)
(define-data-var audit-fee uint u2000000) ;; 2 STX in microSTX
(define-data-var platform-active bool true)

;; Data Maps
(define-map security-analyses
    { analysis-id: uint }
    {
        target-contract: principal,
        auditor: principal,
        block-number: uint,
        risk-level: uint,
        issues-detected: uint,
        report-hash: (string-ascii 64),
        verified-status: bool,
        audit-score: uint
    }
)

(define-map security-auditors
    { auditor-principal: principal }
    {
        trust-rating: uint,
        completed-audits: uint,
        verified-audits: uint,
        auditor-active: bool,
        specialization-score: uint
    }
)

(define-map contract-security-data
    { target-contract: principal }
    {
        most-recent-analysis: uint,
        total-audits: uint,
        highest-security-score: uint,
        last-audit-block: uint
    }
)

;; Authorization map for trusted auditors
(define-map trusted-auditors principal bool)

;; Audit history tracking
(define-map auditor-earnings principal uint)

;; Public Functions

;; Register as a security auditor
(define-public (register-auditor)
    (let ((caller tx-sender))
        (asserts! (var-get platform-active) ERR_ACCESS_DENIED)
        (asserts! (is-none (map-get? security-auditors { auditor-principal: caller })) ERR_AUDITOR_EXISTS)
        (map-set security-auditors 
            { auditor-principal: caller }
            {
                trust-rating: u0,
                completed-audits: u0,
                verified-audits: u0,
                auditor-active: true,
                specialization-score: u0
            }
        )
        (ok true)
    )
)

;; Submit a security analysis
(define-public (submit-analysis (target-contract principal) (risk-level uint) (issues-detected uint) (report-hash (string-ascii 64)) (audit-score uint))
    (let (
        (caller tx-sender)
        (new-analysis-id (+ (var-get analysis-counter) u1))
        (auditor-info (unwrap! (map-get? security-auditors { auditor-principal: caller }) ERR_INVALID_AUDITOR))
    )
        ;; Ensure platform is active and auditor is registered
        (asserts! (var-get platform-active) ERR_ACCESS_DENIED)
        (asserts! (get auditor-active auditor-info) ERR_INVALID_AUDITOR)
        
        ;; Process audit fee payment
        (try! (stx-transfer? (var-get audit-fee) caller PLATFORM_OWNER))
        
        ;; Record security analysis
        (map-set security-analyses
            { analysis-id: new-analysis-id }
            {
                target-contract: target-contract,
                auditor: caller,
                block-number: stacks-block-height,
                risk-level: risk-level,
                issues-detected: issues-detected,
                report-hash: report-hash,
                verified-status: false,
                audit-score: audit-score
            }
        )
        
        ;; Update auditor statistics
        (map-set security-auditors
            { auditor-principal: caller }
            (merge auditor-info { completed-audits: (+ (get completed-audits auditor-info) u1) })
        )
        
        ;; Update contract security tracking
        (let ((contract-info (default-to 
                { most-recent-analysis: u0, total-audits: u0, highest-security-score: u0, last-audit-block: u0 }
                (map-get? contract-security-data { target-contract: target-contract })
            )))
            (map-set contract-security-data
                { target-contract: target-contract }
                {
                    most-recent-analysis: new-analysis-id,
                    total-audits: (+ (get total-audits contract-info) u1),
                    highest-security-score: (if (> audit-score (get highest-security-score contract-info)) 
                                           audit-score 
                                           (get highest-security-score contract-info)),
                    last-audit-block: stacks-block-height
                }
            )
        )
        
        ;; Track auditor earnings
        (let ((current-earnings (default-to u0 (map-get? auditor-earnings caller))))
            (map-set auditor-earnings caller (+ current-earnings (var-get audit-fee)))
        )
        
        ;; Update analysis counter
        (var-set analysis-counter new-analysis-id)
        
        (ok new-analysis-id)
    )
)

;; Verify an analysis (only trusted auditors can verify)
(define-public (verify-analysis (analysis-id uint))
    (let (
        (caller tx-sender)
        (analysis-info (unwrap! (map-get? security-analyses { analysis-id: analysis-id }) ERR_ANALYSIS_NOT_FOUND))
        (original-auditor (get auditor analysis-info))
    )
        ;; Ensure caller is trusted and not verifying their own analysis
        (asserts! (default-to false (map-get? trusted-auditors caller)) ERR_ACCESS_DENIED)
        (asserts! (not (is-eq caller original-auditor)) ERR_ACCESS_DENIED)
        
        ;; Mark analysis as verified
        (map-set security-analyses
            { analysis-id: analysis-id }
            (merge analysis-info { verified-status: true })
        )
        
        ;; Update original auditor's reputation
        (let ((auditor-info (unwrap! (map-get? security-auditors { auditor-principal: original-auditor }) ERR_ANALYSIS_NOT_FOUND)))
            (map-set security-auditors
                { auditor-principal: original-auditor }
                (merge auditor-info { 
                    verified-audits: (+ (get verified-audits auditor-info) u1),
                    trust-rating: (+ (get trust-rating auditor-info) u15),
                    specialization-score: (+ (get specialization-score auditor-info) u5)
                })
            )
        )
        
        (ok true)
    )
)

;; Admin function to grant trusted status to auditors
(define-public (grant-trusted-status (auditor principal))
    (begin
        (asserts! (is-eq tx-sender PLATFORM_OWNER) ERR_ACCESS_DENIED)
        (map-set trusted-auditors auditor true)
        (ok true)
    )
)

;; Admin function to update audit fee
(define-public (update-audit-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender PLATFORM_OWNER) ERR_ACCESS_DENIED)
        (var-set audit-fee new-fee)
        (ok true)
    )
)

;; Admin function to toggle platform status
(define-public (toggle-platform-status)
    (begin
        (asserts! (is-eq tx-sender PLATFORM_OWNER) ERR_ACCESS_DENIED)
        (var-set platform-active (not (var-get platform-active)))
        (ok (var-get platform-active))
    )
)

;; Deactivate auditor account
(define-public (deactivate-auditor)
    (let (
        (caller tx-sender)
        (auditor-info (unwrap! (map-get? security-auditors { auditor-principal: caller }) ERR_INVALID_AUDITOR))
    )
        (map-set security-auditors
            { auditor-principal: caller }
            (merge auditor-info { auditor-active: false })
        )
        (ok true)
    )
)

;; Read-only Functions

;; Get analysis details
(define-read-only (get-analysis (analysis-id uint))
    (map-get? security-analyses { analysis-id: analysis-id })
)

;; Get auditor profile
(define-read-only (get-auditor-profile (auditor-principal principal))
    (map-get? security-auditors { auditor-principal: auditor-principal })
)

;; Get contract security summary
(define-read-only (get-security-summary (target-contract principal))
    (map-get? contract-security-data { target-contract: target-contract })
)

;; Get most recent analysis for a contract
(define-read-only (get-latest-analysis (target-contract principal))
    (let ((contract-info (map-get? contract-security-data { target-contract: target-contract })))
        (match contract-info
            summary (map-get? security-analyses { analysis-id: (get most-recent-analysis summary) })
            none
        )
    )
)

;; Get current analysis counter
(define-read-only (get-analysis-counter)
    (var-get analysis-counter)
)

;; Get current audit fee
(define-read-only (get-audit-fee)
    (var-get audit-fee)
)

;; Check if auditor has trusted status
(define-read-only (has-trusted-status (auditor principal))
    (default-to false (map-get? trusted-auditors auditor))
)

;; Get auditor earnings
(define-read-only (get-auditor-earnings (auditor principal))
    (default-to u0 (map-get? auditor-earnings auditor))
)

;; Check platform status
(define-read-only (is-platform-active)
    (var-get platform-active)
)

;; Get platform owner
(define-read-only (get-platform-owner)
    PLATFORM_OWNER
)