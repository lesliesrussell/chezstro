;; chezstro-i45
;; SLAMBANG 2027: a festival site that uses every part of chezstro.
((title . "SLAMBANG 2027")
 (site . "https://slambang.example")
 (base . "/")
 (format . directory)

 ;; old links keep working; the second follows the parameter along
 (redirects . (("/tix" . "/tickets/")
               ("/artists/[slug]" . "/lineup/[slug]/")))

 ;; French pages live in src/pages/fr/; untranslated ones fall back to English
 (i18n . ((locales "en" "fr")
          (default-locale . "en")
          (fallback . (("fr" . "en")))))

 ;; self-hosted: fetched once from Google, then served from _assets/
 (fonts . (((name . "Anton")
            (css-variable . "--font-anton")
            (provider . google)
            (weights 400)
            (fallbacks "Impact" "sans-serif"))
           ((name . "Space Grotesk")
            (css-variable . "--font-grotesk")
            (provider . google)
            (weights 400 700)
            (fallbacks "system-ui" "sans-serif"))))

 (code-theme . "auto")

 ;; tags content authors can use in .mdoc files, and variables they can read
 (markdoc . ((tags . ((callout . Callout) (kbd . Kbd) (stage . StageBadge)))
             (variables . ((year . "2027") (city . "Port Chez") (gates . "14:00")))))

 ;; checked when a build or server starts; put real values in .env
 (env . ((FESTIVAL_START string public (default . "2027-07-16T14:00:00+02:00"))
         (PUBLIC_STREAM_URL string client public (default . "https://radio.slambang.example/live"))
         (CAPACITY integer (default . 12000))
         ;; no default: without it in .env the server won't start
         (BACKSTAGE_PASSWORD string secret)))

 ;; one copy of each framework, shared by every island (versions match node_modules)
 (import-map . (("react" . "https://esm.sh/react@19.3.1")
                ("react-dom/client" . "https://esm.sh/react-dom@19.3.1/client")
                ("react/jsx-runtime" . "https://esm.sh/react@19.3.1/jsx-runtime")
                ("preact" . "https://esm.sh/preact@11.3.0")
                ("preact/hooks" . "https://esm.sh/preact@11.3.0/hooks")
                ("preact/jsx-runtime" . "https://esm.sh/preact@11.3.0/jsx-runtime")
                ("vue" . "https://esm.sh/vue@3.5.47")
                ("svelte" . "https://esm.sh/svelte@5.61.1")
                ("svelte/" . "https://esm.sh/svelte@5.61.1/")
                ("solid-js" . "https://esm.sh/solid-js@1.9.21")
                ("solid-js/" . "https://esm.sh/solid-js@1.9.21/")))

 (prefetch . ((prefetch-all . #t) (default-strategy . "hover")))

 ;; a policy on every built page; plausible.io is allowed for the analytics
 (csp . ((script-resources . ("'self'" "https://plausible.io"))
         (directives . ("img-src 'self' data:" "connect-src 'self' https://plausible.io"
                        "object-src 'none'" "base-uri 'self'"))))

 (analytics . ((plausible . "slambang.example")))
 (robots . ((policies . (((user-agent . "*") (allow . "/") (disallow . ("/backstage/" "/api/")))
                         ((user-agent . "GPTBot") (disallow . "/"))))))

 (session . ((driver . memory) (cookie . "slambang_session") (ttl . 7200)))

 ;; build writes dist/_server: `sh dist/_server/run` serves everything
 (adapter . standalone)

 (integrations . ("src/integrations/festival.ss" "robots" "analytics" "sitemap")))
