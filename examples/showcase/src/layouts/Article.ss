;; chezstro-i45
;; Markdown pages (`layout: Article`) and news posts: a headline, a table of
;; contents from the headings, and the body in readable type.
(define-component (Article title [summary #f] [kicker "Read"] [headings '()] [frontmatter '()] [url "/"])
  `(Base (@ (title ,title) (description ,(or summary title)))
     (article (@ (class "mx-auto max-w-6xl px-5 py-16 md:grid md:grid-cols-[1fr_16rem] md:gap-12"))
       (div
         (p (@ (class "chip")) ,kicker)
         (h1 (@ (class "shout mt-4 text-6xl md:text-8xl") (transition-name ,(string-append "title-" (slugify title)))) ,title)
         ,(if summary `(p (@ (class "mt-5 text-xl text-white/75")) ,summary) "")
         (div (@ (class "prose mt-10")) (slot)))
       ,(let ([toc (filter (lambda (h) (memv (alist-ref h 'depth) '(2 3))) headings)])
          (if (null? toc)
              ""
              `(aside (@ (class "no-print hidden md:block"))
                 (nav (@ (class "sticky top-24 card p-5") (aria-label "On this page"))
                   (p (@ (class "display text-lime text-lg")) "On this page")
                   (ul (@ (class "mt-3 space-y-2 text-sm"))
                     ,@(map (lambda (h)
                              `(li (@ (class ,(if (= (alist-ref h 'depth) 3) "pl-3" #f)))
                                 (a (@ (href ,(string-append "#" (alist-ref h 'slug))) (class "hover:text-lime"))
                                    ,(alist-ref h 'text))))
                            toc)))))))))
