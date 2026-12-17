;; chezstro-i45
;; The confirmation email. No page uses it: tools/ticket-email.ss renders it
;; through the Container API, the way a mail job on another server would.
(define-component (TicketEmail name tier [qty 1])
  `(div (@ (class "email"))
     (h1 "You're in, " ,name "!")
     (p ,(number->string qty) " × " (strong ,tier) " for SLAMBANG 2027.")
     (p "Gates open at 14:00 on Friday 16 July. Bring this email, or don't: your wristband is waiting at the box office.")
     (p (a (@ (href ,(site-url "/schedule/"))) "Plan your weekend →"))
     (style ".email { font-family: system-ui, sans-serif; max-width: 36rem; padding: 2rem; background: #0c0618; color: #fff; border-radius: 1rem; }
             h1 { color: #c4ff2e; } a { color: #2ee6ff; }")))
