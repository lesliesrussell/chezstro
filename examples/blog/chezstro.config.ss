;; chezstro-jvb
((site . "https://example.com")
 (base . "/")
 (out-dir . "dist")
 ;; chezstro-9ms: old URLs keep working
 (redirects . (("/home" . "/")
               ("/posts/[slug]" . "/blog/[slug]/"))))
