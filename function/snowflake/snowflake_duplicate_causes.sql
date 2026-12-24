{#
  Finds duplicated keys in a table and lists the columns that differ between the duplicated rows.
  relation : the table to check, e.g. ref('customers')
  key      : the column (or expression) that should be unique
  control  : the name of the check, as shown in the sheet and in Slack
  filter   : optional condition, e.g. 'contact_id is not null'
#}
{% macro duplicate_causes(relation, key, control, filter=none) %}
select control, value, nb_rows, caused_by, differences
from (
    with duplicates as (
        select
            ({{ key }})::varchar as key_value,
            object_construct_keep_null(*) as row_data
        from {{ relation }}
        {% if filter %}where {{ filter }}{% endif %}
        qualify count(*) over (partition by {{ key }}) > 1
    ),

    ids as (
        select key_value, count(*) as nb_rows
        from duplicates
        group by key_value
    ),

    unpivoted as (
        select
            d.key_value,
            f.key::varchar as column_name,
            coalesce(f.value::varchar, 'NULL') as column_value
        from duplicates d,
            lateral flatten(input => d.row_data) f
    ),

    causes as (
        select
            key_value,
            column_name,
            -- Personal data is not copied to the sheet: only the column name is shown
            iff(
                regexp_like(column_name, '.*(PII|EMAIL|NAME|PHONE|ADDRESS|IBAN).*', 'i'),
                '[hidden]',
                listagg(distinct column_value, ' | ') within group (order by column_value)
            ) as differing_values
        from unpivoted
        group by key_value, column_name
        having count(distinct column_value) > 1
    )

    select
        '{{ control }}' as control,
        i.key_value as value,
        i.nb_rows,
        coalesce(
            nullif(listagg(c.column_name, ', ') within group (order by c.column_name), ''),
            'fully identical rows'
        ) as caused_by,
        left(
            listagg(c.column_name || ': ' || c.differing_values, '\n') within group (order by c.column_name),
            5000
        ) as differences
    from ids i
    left join causes c on equal_null(c.key_value, i.key_value)
    group by i.key_value, i.nb_rows
)
{% endmacro %}
