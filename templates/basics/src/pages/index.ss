;; chezstro-r4d.1
;; The home page. A page file is evaluated top to bottom and its last value
;; (SXML) is the page. Replace (Welcome) with your own content, then delete
;; src/components/Welcome.ss.
`(Layout (@ (title ,(config-ref 'title "chezstro")))
   (Welcome))
