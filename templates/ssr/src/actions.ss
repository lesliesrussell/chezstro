;; chezstro-pfu.2
;; Actions: server functions with checked input. A form posts to
;; (action-url 'shout) and the page reads (action-result 'shout); scripts
;; call them with fetch, or with /_chezstro/actions.js:
;;   import { actions } from "/_chezstro/actions.js";
;;   const { data, error } = await actions.shout({ message: "hi" });
(define-action 'shout
  '((message string (min . 1) (max . 80)))
  (lambda (input)
    (string-append (string-upcase (alist-ref input 'message)) "!")))
