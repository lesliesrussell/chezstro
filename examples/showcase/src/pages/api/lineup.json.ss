;; chezstro-i45
;; A prerendered endpoint: built once into dist/api/lineup.json.
(json->string
  (list->vector
    (map (lambda (a)
           `((id . ,(entry-id a)) (name . ,(entry-ref a 'name)) (genre . ,(entry-ref a 'genre))
             (day . ,(entry-ref a 'day)) (stage . ,(reference-id (entry-ref a 'stage)))
             (url . ,(site-url (string-append "/lineup/" (entry-slug a) "/")))))
         (sort-by 'name (get-collection "artists")))))
