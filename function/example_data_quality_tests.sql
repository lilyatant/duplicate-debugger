-- Example model: one block per check. Replace the tables and columns with your own.
{{ duplicate_causes(ref('visitors'), 'visitor_id', 'Duplicate visitor_id in Visitors', 'visitor_id is not null') }}
union all
{{ duplicate_causes(ref('members'), 'member_email', 'Duplicate member_email in members') }}
union all
{{ duplicate_causes(ref('book_authors'), 'author_email', 'Duplicate author_email in book_authors') }}
union all
-- The key can also be a combination of columns
{{ duplicate_causes(ref('borrowed_books'), "concat(member_id, '-', book_id)", 'Duplicate member_id + book_id in borrowed_books') }}
