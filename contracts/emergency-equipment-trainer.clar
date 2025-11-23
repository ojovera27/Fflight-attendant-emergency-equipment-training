;; Emergency Equipment Trainer Smart Contract
;; Manages flight attendant emergency equipment training, competency verification, and certification tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-score (err u104))
(define-constant err-expired (err u105))
(define-constant err-not-certified (err u106))

;; Data Variables
(define-data-var training-session-counter uint u0)
(define-data-var certification-counter uint u0)
(define-data-var assessment-counter uint u0)

;; Equipment Types
(define-constant equipment-life-vest u1)
(define-constant equipment-oxygen-mask u2)
(define-constant equipment-fire-extinguisher u3)
(define-constant equipment-emergency-exit u4)
(define-constant equipment-first-aid-kit u5)

;; Data Maps

;; Authorized trainers who can conduct training sessions
(define-map authorized-trainers
    principal
    {
        name: (string-ascii 100),
        certification-id: (string-ascii 50),
        authorized-at: uint,
        active: bool
    }
)

;; Training sessions
(define-map training-sessions
    uint
    {
        trainer: principal,
        equipment-type: uint,
        session-date: uint,
        duration-minutes: uint,
        location: (string-ascii 100),
        max-participants: uint,
        status: (string-ascii 20),
        created-at: uint
    }
)

;; Training attendance records
(define-map training-attendance
    { session-id: uint, attendee: principal }
    {
        attended: bool,
        completion-status: (string-ascii 20),
        notes: (string-ascii 500),
        recorded-at: uint
    }
)

;; Competency assessments
(define-map competency-assessments
    uint
    {
        attendee: principal,
        equipment-type: uint,
        assessor: principal,
        score: uint,
        max-score: uint,
        passed: bool,
        feedback: (string-ascii 500),
        assessed-at: uint
    }
)

;; Certifications
(define-map certifications
    uint
    {
        crew-member: principal,
        equipment-type: uint,
        issued-by: principal,
        issue-date: uint,
        expiry-date: uint,
        certification-number: (string-ascii 50),
        status: (string-ascii 20)
    }
)

;; Crew member certification lookup
(define-map crew-certifications
    { crew-member: principal, equipment-type: uint }
    uint  ;; certification-id
)

;; Public Functions

;; Authorize a trainer
(define-public (authorize-trainer (trainer principal) (name (string-ascii 100)) (cert-id (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-trainers trainer {
            name: name,
            certification-id: cert-id,
            authorized-at: block-height,
            active: true
        }))
    )
)

;; Deactivate a trainer
(define-public (deactivate-trainer (trainer principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (match (map-get? authorized-trainers trainer)
            trainer-data (ok (map-set authorized-trainers trainer
                (merge trainer-data { active: false })))
            err-not-found
        )
    )
)

;; Create a training session
(define-public (create-training-session 
    (equipment-type uint)
    (session-date uint)
    (duration-minutes uint)
    (location (string-ascii 100))
    (max-participants uint))
    (let
        (
            (session-id (+ (var-get training-session-counter) u1))
            (trainer-data (unwrap! (map-get? authorized-trainers tx-sender) err-unauthorized))
        )
        (asserts! (get active trainer-data) err-unauthorized)
        (map-set training-sessions session-id {
            trainer: tx-sender,
            equipment-type: equipment-type,
            session-date: session-date,
            duration-minutes: duration-minutes,
            location: location,
            max-participants: max-participants,
            status: "scheduled",
            created-at: block-height
        })
        (var-set training-session-counter session-id)
        (ok session-id)
    )
)

;; Record training attendance
(define-public (record-attendance
    (session-id uint)
    (attendee principal)
    (completion-status (string-ascii 20))
    (notes (string-ascii 500)))
    (let
        (
            (session (unwrap! (map-get? training-sessions session-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get trainer session)) err-unauthorized)
        (ok (map-set training-attendance
            { session-id: session-id, attendee: attendee }
            {
                attended: true,
                completion-status: completion-status,
                notes: notes,
                recorded-at: block-height
            }
        ))
    )
)

;; Conduct competency assessment
(define-public (conduct-assessment
    (attendee principal)
    (equipment-type uint)
    (score uint)
    (max-score uint)
    (feedback (string-ascii 500)))
    (let
        (
            (assessment-id (+ (var-get assessment-counter) u1))
            (trainer-data (unwrap! (map-get? authorized-trainers tx-sender) err-unauthorized))
            (passed (>= score (/ (* max-score u7) u10)))  ;; 70% passing score
        )
        (asserts! (get active trainer-data) err-unauthorized)
        (asserts! (<= score max-score) err-invalid-score)
        (map-set competency-assessments assessment-id {
            attendee: attendee,
            equipment-type: equipment-type,
            assessor: tx-sender,
            score: score,
            max-score: max-score,
            passed: passed,
            feedback: feedback,
            assessed-at: block-height
        })
        (var-set assessment-counter assessment-id)
        (ok { assessment-id: assessment-id, passed: passed })
    )
)

;; Issue certification
(define-public (issue-certification
    (crew-member principal)
    (equipment-type uint)
    (cert-number (string-ascii 50))
    (validity-blocks uint))
    (let
        (
            (cert-id (+ (var-get certification-counter) u1))
            (trainer-data (unwrap! (map-get? authorized-trainers tx-sender) err-unauthorized))
        )
        (asserts! (get active trainer-data) err-unauthorized)
        (map-set certifications cert-id {
            crew-member: crew-member,
            equipment-type: equipment-type,
            issued-by: tx-sender,
            issue-date: block-height,
            expiry-date: (+ block-height validity-blocks),
            certification-number: cert-number,
            status: "active"
        })
        (map-set crew-certifications
            { crew-member: crew-member, equipment-type: equipment-type }
            cert-id
        )
        (var-set certification-counter cert-id)
        (ok cert-id)
    )
)

;; Renew certification
(define-public (renew-certification
    (crew-member principal)
    (equipment-type uint)
    (validity-blocks uint))
    (let
        (
            (cert-id (unwrap! (map-get? crew-certifications
                { crew-member: crew-member, equipment-type: equipment-type }) err-not-found))
            (cert-data (unwrap! (map-get? certifications cert-id) err-not-found))
            (trainer-data (unwrap! (map-get? authorized-trainers tx-sender) err-unauthorized))
        )
        (asserts! (get active trainer-data) err-unauthorized)
        (ok (map-set certifications cert-id
            (merge cert-data {
                issue-date: block-height,
                expiry-date: (+ block-height validity-blocks),
                status: "active"
            })
        ))
    )
)

;; Revoke certification
(define-public (revoke-certification (cert-id uint))
    (let
        (
            (cert-data (unwrap! (map-get? certifications cert-id) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set certifications cert-id
            (merge cert-data { status: "revoked" })
        ))
    )
)

;; Read-only functions

;; Check if trainer is authorized
(define-read-only (is-authorized-trainer (trainer principal))
    (match (map-get? authorized-trainers trainer)
        trainer-data (ok (get active trainer-data))
        (ok false)
    )
)

;; Get training session details
(define-read-only (get-training-session (session-id uint))
    (ok (map-get? training-sessions session-id))
)

;; Get attendance record
(define-read-only (get-attendance-record (session-id uint) (attendee principal))
    (ok (map-get? training-attendance { session-id: session-id, attendee: attendee }))
)

;; Get assessment details
(define-read-only (get-assessment (assessment-id uint))
    (ok (map-get? competency-assessments assessment-id))
)

;; Get certification details
(define-read-only (get-certification (cert-id uint))
    (ok (map-get? certifications cert-id))
)

;; Get crew member certification for specific equipment
(define-read-only (get-crew-certification (crew-member principal) (equipment-type uint))
    (match (map-get? crew-certifications { crew-member: crew-member, equipment-type: equipment-type })
        cert-id (ok (map-get? certifications cert-id))
        (ok none)
    )
)

;; Check if certification is valid
(define-read-only (is-certification-valid (crew-member principal) (equipment-type uint))
    (match (map-get? crew-certifications { crew-member: crew-member, equipment-type: equipment-type })
        cert-id (match (map-get? certifications cert-id)
            cert-data (ok (and
                (is-eq (get status cert-data) "active")
                (> (get expiry-date cert-data) block-height)
            ))
            (ok false)
        )
        (ok false)
    )
)

;; Get total training sessions
(define-read-only (get-total-sessions)
    (ok (var-get training-session-counter))
)

;; Get total certifications issued
(define-read-only (get-total-certifications)
    (ok (var-get certification-counter))
)

;; Get total assessments conducted
(define-read-only (get-total-assessments)
    (ok (var-get assessment-counter))
)

;; Get trainer information
(define-read-only (get-trainer-info (trainer principal))
    (ok (map-get? authorized-trainers trainer))
)


;; title: emergency-equipment-trainer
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

