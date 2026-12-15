;; chezstro-r4d.1
;; (output . server) renders every page for each request. Opt a page back
;; into the static build with (define prerender #t).
((title . "My chezstro app")
 (base . "/")
 (output . server)
 ;; chezstro-r4d.6: `chezstro build` also writes dist/_server, a server that
 ;; runs anywhere Chez Scheme 10 is installed: sh dist/_server/run
 (adapter . standalone))
