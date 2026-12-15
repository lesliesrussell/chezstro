;; chezstro-r4d.1
;; GET /api/hello.json?name=Ada  →  {"message":"Hello, Ada!", ...}
(let ([name (or (request-query "name") "world")])
  (response (json->string `((message . ,(string-append "Hello, " name "!"))
                            (method . ,(request-method))
                            (time . ,(date-and-time))))
            200
            '(("Content-Type" . "application/json") ("Cache-Control" . "no-store"))))
