;; chezstro-r4d.1
;; Built once by `chezstro build` and served as a file.
(define prerender #t)

`(Layout (@ (title "About"))
   (h1 "About")
   (p "This page was prerendered at build time, on " ,(date-and-time) ". "
      "Static pages and on-demand pages live side by side: put "
      (code "(define prerender #t)") " in a page to build it ahead of time.")
   (p "Run " (code "chezstro serve") " in production. It serves " (code "dist/")
      " and renders the other pages for each request."))
