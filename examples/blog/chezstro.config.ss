;; chezstro-jvb
((site . "https://example.com")
 (base . "/")
 (out-dir . "dist")
 ;; chezstro-9ms: old URLs keep working
 (redirects . (("/home" . "/")
               ("/posts/[slug]" . "/blog/[slug]/")))
 ;; chezstro-dx4: French pages live in src/pages/fr/; untranslated ones
 ;; redirect to English
 (i18n . ((locales "en" "fr")
          (default-locale . "en")
          (fallback . (("fr" . "en"))))))
