;; PrintDAO - Decentralized Magazine Publishing Platform
;; A peer-reviewed editorial system for collaborative content creation

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-article-not-found (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-reviewed (err u104))
(define-constant err-not-editor (err u105))
(define-constant err-author-cannot-review (err u106))
(define-constant err-insufficient-reviews (err u107))
(define-constant err-already-published (err u108))
(define-constant err-invalid-article-id (err u109))
(define-constant err-editor-exists (err u110))
(define-constant err-editor-not-found (err u111))
(define-constant err-invalid-input (err u112))
(define-constant err-review-not-found (err u113))

;; Article status constants
(define-constant status-submitted u1)
(define-constant status-under-review u2)
(define-constant status-approved u3)
(define-constant status-published u4)
(define-constant status-rejected u5)
(define-constant status-withdrawn u6)

;; Platform configuration
(define-data-var article-counter uint u0)
(define-data-var review-counter uint u0)
(define-data-var min-reviews-required uint u3)
(define-data-var approval-threshold uint u66) ;; 66% approval required
(define-data-var platform-fee uint u100000) ;; 0.1 STX in microSTX
(define-data-var total-articles-published uint u0)
(define-data-var total-editors uint u0)

;; Data Maps

;; Article storage with comprehensive metadata
(define-map articles
  { article-id: uint }
  {
    author: principal,
    title: (string-ascii 256),
    content-hash: (string-ascii 128),
    category: (string-ascii 64),
    status: uint,
    submission-timestamp: uint,
    publication-timestamp: uint,
    review-count: uint,
    approval-votes: uint,
    rejection-votes: uint,
    revision-count: uint,
    views: uint
  }
)

;; Editor registry with reputation tracking
(define-map editors
  { editor: principal }
  {
    appointed-at: uint,
    is-active: bool,
    total-reviews: uint,
    approved-count: uint,
    rejected-count: uint,
    reputation-score: uint,
    specialization: (string-ascii 64)
  }
)

;; Author profiles with reputation system
(define-map authors
  { author: principal }
  {
    total-submissions: uint,
    published-articles: uint,
    rejected-articles: uint,
    reputation-points: uint,
    first-submission: uint,
    last-activity: uint
  }
)

;; Review records for transparency
(define-map reviews
  { review-id: uint }
  {
    article-id: uint,
    editor: principal,
    approved: bool,
    review-comment: (string-ascii 512),
    timestamp: uint,
    review-weight: uint
  }
)

;; Track which editors reviewed which articles
(define-map editor-article-reviews
  { editor: principal, article-id: uint }
  { reviewed: bool, review-id: uint }
)

;; Category registry for organization
(define-map article-categories
  { category: (string-ascii 64) }
  { article-count: uint, is-active: bool }
)

;; Platform statistics
(define-map platform-stats
  { stat-key: (string-ascii 32) }
  { value: uint }
)

;; Private helper functions

(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-editor (user principal))
  (match (map-get? editors { editor: user })
    editor-data (get is-active editor-data)
    false
  )
)

(define-private (has-editor-reviewed (editor principal) (article-id uint))
  (match (map-get? editor-article-reviews { editor: editor, article-id: article-id })
    review-data (get reviewed review-data)
    false
  )
)

(define-private (calculate-approval-percentage (approvals uint) (total uint))
  (if (is-eq total u0)
    u0
    (/ (* approvals u100) total)
  )
)

(define-private (update-author-stats (author principal) (published bool))
  (let
    (
      (current-stats (default-to
        { total-submissions: u0, published-articles: u0, rejected-articles: u0,
          reputation-points: u0, first-submission: stacks-block-height, last-activity: stacks-block-height }
        (map-get? authors { author: author })
      ))
    )
    (map-set authors
      { author: author }
      (merge current-stats {
        published-articles: (if published (+ (get published-articles current-stats) u1) (get published-articles current-stats)),
        rejected-articles: (if published (get rejected-articles current-stats) (+ (get rejected-articles current-stats) u1)),
        reputation-points: (if published (+ (get reputation-points current-stats) u10) (get reputation-points current-stats)),
        last-activity: stacks-block-height
      })
    )
  )
)

(define-private (update-editor-stats (editor principal) (approved bool))
  (let
    (
      (current-stats (unwrap-panic (map-get? editors { editor: editor })))
    )
    (map-set editors
      { editor: editor }
      (merge current-stats {
        total-reviews: (+ (get total-reviews current-stats) u1),
        approved-count: (if approved (+ (get approved-count current-stats) u1) (get approved-count current-stats)),
        rejected-count: (if approved (get rejected-count current-stats) (+ (get rejected-count current-stats) u1)),
        reputation-score: (+ (get reputation-score current-stats) u1)
      })
    )
  )
)

(define-private (increment-category-count (category (string-ascii 64)))
  (let
    (
      (current-data (default-to { article-count: u0, is-active: true }
        (map-get? article-categories { category: category })
      ))
    )
    (map-set article-categories
      { category: category }
      { article-count: (+ (get article-count current-data) u1), is-active: true }
    )
  )
)

;; Public functions - Author operations

;; Submit a new article for peer review
(define-public (submit-article (title (string-ascii 256)) (content-hash (string-ascii 128)) (category (string-ascii 64)))
  (let
    (
      (new-article-id (+ (var-get article-counter) u1))
      (author-data (default-to
        { total-submissions: u0, published-articles: u0, rejected-articles: u0,
          reputation-points: u0, first-submission: stacks-block-height, last-activity: stacks-block-height }
        (map-get? authors { author: tx-sender })
      ))
    )
    (asserts! (> (len title) u0) err-invalid-input)
    (asserts! (> (len content-hash) u0) err-invalid-input)
    (asserts! (> (len category) u0) err-invalid-input)
    
    (map-set articles
      { article-id: new-article-id }
      {
        author: tx-sender,
        title: title,
        content-hash: content-hash,
        category: category,
        status: status-submitted,
        submission-timestamp: stacks-block-height,
        publication-timestamp: u0,
        review-count: u0,
        approval-votes: u0,
        rejection-votes: u0,
        revision-count: u0,
        views: u0
      }
    )
    
    (map-set authors
      { author: tx-sender }
      (merge author-data {
        total-submissions: (+ (get total-submissions author-data) u1),
        last-activity: stacks-block-height
      })
    )
    
    (increment-category-count category)
    (var-set article-counter new-article-id)
    (ok new-article-id)
  )
)

;; Revise article content based on editor feedback
(define-public (revise-article (article-id uint) (new-content-hash (string-ascii 128)))
  (let
    (
      (article-data (unwrap! (map-get? articles { article-id: article-id }) err-article-not-found))
    )
    (asserts! (is-eq (get author article-data) tx-sender) err-not-authorized)
    (asserts! (or (is-eq (get status article-data) status-submitted) 
                  (is-eq (get status article-data) status-under-review)) err-invalid-status)
    (asserts! (> (len new-content-hash) u0) err-invalid-input)
    
    (map-set articles
      { article-id: article-id }
      (merge article-data {
        content-hash: new-content-hash,
        revision-count: (+ (get revision-count article-data) u1),
        status: status-submitted
      })
    )
    (ok true)
  )
)

;; Author withdraws article from review process
(define-public (withdraw-article (article-id uint))
  (let
    (
      (article-data (unwrap! (map-get? articles { article-id: article-id }) err-article-not-found))
    )
    (asserts! (is-eq (get author article-data) tx-sender) err-not-authorized)
    (asserts! (not (is-eq (get status article-data) status-published)) err-already-published)
    
    (map-set articles
      { article-id: article-id }
      (merge article-data { status: status-withdrawn })
    )
    (ok true)
  )
)

;; Public functions - Editor operations

;; Editor reviews an article with approval/rejection vote
(define-public (review-article (article-id uint) (approved bool) (comment (string-ascii 512)))
  (let
    (
      (article-data (unwrap! (map-get? articles { article-id: article-id }) err-article-not-found))
      (new-review-id (+ (var-get review-counter) u1))
      (review-weight u1)
    )
    (asserts! (is-editor tx-sender) err-not-editor)
    (asserts! (not (is-eq (get author article-data) tx-sender)) err-author-cannot-review)
    (asserts! (not (has-editor-reviewed tx-sender article-id)) err-already-reviewed)
    (asserts! (or (is-eq (get status article-data) status-submitted)
                  (is-eq (get status article-data) status-under-review)) err-invalid-status)
    
    ;; Record the review
    (map-set reviews
      { review-id: new-review-id }
      {
        article-id: article-id,
        editor: tx-sender,
        approved: approved,
        review-comment: comment,
        timestamp: stacks-block-height,
        review-weight: review-weight
      }
    )
    
    ;; Mark editor as having reviewed this article
    (map-set editor-article-reviews
      { editor: tx-sender, article-id: article-id }
      { reviewed: true, review-id: new-review-id }
    )
    
    ;; Update article with review data
    (map-set articles
      { article-id: article-id }
      (merge article-data {
        status: status-under-review,
        review-count: (+ (get review-count article-data) u1),
        approval-votes: (if approved (+ (get approval-votes article-data) review-weight) (get approval-votes article-data)),
        rejection-votes: (if approved (get rejection-votes article-data) (+ (get rejection-votes article-data) review-weight))
      })
    )
    
    ;; Update editor stats
    (update-editor-stats tx-sender approved)
    (var-set review-counter new-review-id)
    (ok new-review-id)
  )
)

;; Finalize review process and determine article fate
(define-public (finalize-review (article-id uint))
  (let
    (
      (article-data (unwrap! (map-get? articles { article-id: article-id }) err-article-not-found))
      (total-reviews (get review-count article-data))
      (approvals (get approval-votes article-data))
      (rejections (get rejection-votes article-data))
      (approval-pct (calculate-approval-percentage approvals total-reviews))
    )
    (asserts! (is-editor tx-sender) err-not-editor)
    (asserts! (is-eq (get status article-data) status-under-review) err-invalid-status)
    (asserts! (>= total-reviews (var-get min-reviews-required)) err-insufficient-reviews)
    
    (if (>= approval-pct (var-get approval-threshold))
      ;; Article approved
      (begin
        (map-set articles
          { article-id: article-id }
          (merge article-data { status: status-approved })
        )
        (update-author-stats (get author article-data) true)
        (ok { approved: true, percentage: approval-pct })
      )
      ;; Article rejected
      (begin
        (map-set articles
          { article-id: article-id }
          (merge article-data { status: status-rejected })
        )
        (update-author-stats (get author article-data) false)
        (ok { approved: false, percentage: approval-pct })
      )
    )
  )
)

;; Publish an approved article
(define-public (publish-article (article-id uint))
  (let
    (
      (article-data (unwrap! (map-get? articles { article-id: article-id }) err-article-not-found))
    )
    (asserts! (or (is-editor tx-sender) (is-eq (get author article-data) tx-sender)) err-not-authorized)
    (asserts! (is-eq (get status article-data) status-approved) err-invalid-status)
    
    (map-set articles
      { article-id: article-id }
      (merge article-data {
        status: status-published,
        publication-timestamp: stacks-block-height
      })
    )
    
    (var-set total-articles-published (+ (var-get total-articles-published) u1))
    (ok true)
  )
)

;; Public functions - Admin operations

;; Appoint a new editor to the platform
(define-public (appoint-editor (new-editor principal) (specialization (string-ascii 64)))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (not (is-editor new-editor)) err-editor-exists)
    
    (map-set editors
      { editor: new-editor }
      {
        appointed-at: stacks-block-height,
        is-active: true,
        total-reviews: u0,
        approved-count: u0,
        rejected-count: u0,
        reputation-score: u0,
        specialization: specialization
      }
    )
    
    (var-set total-editors (+ (var-get total-editors) u1))
    (ok true)
  )
)

;; Remove or deactivate an editor
(define-public (remove-editor (editor principal))
  (let
    (
      (editor-data (unwrap! (map-get? editors { editor: editor }) err-editor-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set editors
      { editor: editor }
      (merge editor-data { is-active: false })
    )
    (ok true)
  )
)

;; Update platform configuration parameters
(define-public (update-min-reviews (new-min uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> new-min u0) err-invalid-input)
    (var-set min-reviews-required new-min)
    (ok true)
  )
)

(define-public (update-approval-threshold (new-threshold uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (and (> new-threshold u0) (<= new-threshold u100)) err-invalid-input)
    (var-set approval-threshold new-threshold)
    (ok true)
  )
)

(define-public (update-platform-fee (new-fee uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set platform-fee new-fee)
    (ok true)
  )
)

;; Read-only functions - Query operations

;; Get complete article details
(define-read-only (get-article (article-id uint))
  (map-get? articles { article-id: article-id })
)

;; Get article status
(define-read-only (get-article-status (article-id uint))
  (match (map-get? articles { article-id: article-id })
    article-data (ok (get status article-data))
    err-article-not-found
  )
)

;; Get review details
(define-read-only (get-review (review-id uint))
  (map-get? reviews { review-id: review-id })
)

;; Get editor profile
(define-read-only (get-editor-profile (editor principal))
  (map-get? editors { editor: editor })
)

;; Check if user is an active editor
(define-read-only (check-is-editor (user principal))
  (ok (is-editor user))
)

;; Get author profile and statistics
(define-read-only (get-author-stats (author principal))
  (map-get? authors { author: author })
)

;; Get author reputation score
(define-read-only (get-author-reputation (author principal))
  (match (map-get? authors { author: author })
    author-data (ok (get reputation-points author-data))
    (ok u0)
  )
)

;; Get total articles submitted by author
(define-read-only (get-author-article-count (author principal))
  (match (map-get? authors { author: author })
    author-data (ok (get total-submissions author-data))
    (ok u0)
  )
)

;; Get platform statistics
(define-read-only (get-total-articles)
  (ok (var-get article-counter))
)

(define-read-only (get-total-published)
  (ok (var-get total-articles-published))
)

(define-read-only (get-total-reviews)
  (ok (var-get review-counter))
)

(define-read-only (get-total-editors)
  (ok (var-get total-editors))
)

(define-read-only (get-platform-config)
  (ok {
    min-reviews: (var-get min-reviews-required),
    approval-threshold: (var-get approval-threshold),
    platform-fee: (var-get platform-fee)
  })
)

;; Get category information
(define-read-only (get-category-stats (category (string-ascii 64)))
  (map-get? article-categories { category: category })
)

;; Check if editor has reviewed specific article
(define-read-only (has-reviewed (editor principal) (article-id uint))
  (ok (has-editor-reviewed editor article-id))
)

;; Get review statistics for an article
(define-read-only (get-article-review-stats (article-id uint))
  (match (map-get? articles { article-id: article-id })
    article-data (ok {
      total-reviews: (get review-count article-data),
      approvals: (get approval-votes article-data),
      rejections: (get rejection-votes article-data),
      status: (get status article-data)
    })
    err-article-not-found
  )
)

;; Calculate editor performance metrics
(define-read-only (get-editor-performance (editor principal))
  (match (map-get? editors { editor: editor })
    editor-data (ok {
      total-reviews: (get total-reviews editor-data),
      approval-rate: (if (> (get total-reviews editor-data) u0)
        (/ (* (get approved-count editor-data) u100) (get total-reviews editor-data))
        u0
      ),
      reputation: (get reputation-score editor-data),
      is-active: (get is-active editor-data)
    })
    err-editor-not-found
  )
)

