-- Finds duplicated IDs in a table and lists the columns that differ between the duplicated rows.
-- p_table : the table to check, e.g. 'my_project.my_dataset.my_table'
-- p_id    : the column that should be unique
-- p_mode  : 'summary' (one line for the table) or 'detail' (one line per duplicated ID)
create or replace procedure `my_project.my_dataset.find_duplicate_causes`(p_table string, p_id string, p_mode string)
begin
  declare v_table string default replace(p_table, '`', '');
  declare v_dataset string default regexp_extract(v_table, r'^(.*)\.[^.]+$');
  declare v_name string default regexp_extract(v_table, r'([^.]+)$');
  declare v_columns string;
  declare v_base string;

  if p_mode is null or p_mode not in ('summary', 'detail') then
    raise using message = 'p_mode must be summary or detail';
  end if;

  -- 1. List all columns of the table
  execute immediate format("""
    select string_agg(
      format("struct('%%s' as column_name, to_json_string(t.`%%s`) as column_value)", column_name, column_name),
      ', ' order by ordinal_position
    )
    from `%s`.INFORMATION_SCHEMA.COLUMNS
    where table_name = @name
      and is_hidden = 'NO'
  """, v_dataset)
  into v_columns
  using v_name as name;

  if v_columns is null then
    raise using message = concat('Table not found: ', v_table);
  end if;

  -- 2. Shared logic: duplicated IDs and the columns that differ
  set v_base = format("""
    with duplicates as (
      select *
      from `%s`
      where true
      qualify count(*) over (partition by `%s`) > 1
    ),

    ids as (
      select
        coalesce(cast(t.`%s` as string), 'NULL') as id_value,
        count(*) as nb_rows
      from duplicates t
      group by 1
    ),

    unpivoted as (
      select
        coalesce(cast(t.`%s` as string), 'NULL') as id_value,
        c.column_name,
        c.column_value
      from duplicates t,
        unnest([%s]) c
    ),

    causes as (
      select
        id_value,
        column_name,
        string_agg(distinct column_value, ' | ' order by column_value) as differing_values
      from unpivoted
      group by id_value, column_name
      having count(distinct column_value) > 1
    )
  """, v_table, p_id, p_id, p_id, v_columns);

  if p_mode = 'detail' then

    -- 3a. One line per duplicated ID
    execute immediate concat(v_base, """
      select
        i.id_value,
        i.nb_rows,
        coalesce(string_agg(c.column_name, ', ' order by c.column_name), 'fully identical rows') as caused_by,
        string_agg(concat(c.column_name, ': ', c.differing_values), '\\n' order by c.column_name) as differences
      from ids i
      left join causes c on c.id_value = i.id_value
      group by i.id_value, i.nb_rows
      order by i.nb_rows desc, i.id_value
    """);

  else

    -- 3b. One line for the whole table
    execute immediate concat(v_base, """
      , column_counts as (
        select column_name, count(*) as nb_ids
        from causes
        group by column_name
      ),

      summary as (
        select
          (select count(*) from ids) as nb_duplicated_ids,
          (select coalesce(sum(nb_rows - 1), 0) from ids) as nb_extra_rows,
          (select count(*) from ids) - (select count(distinct id_value) from causes) as nb_identical_ids,
          (
            select string_agg(concat(column_name, ' (', cast(nb_ids as string), ')'), ', ' order by nb_ids desc, column_name)
            from column_counts
          ) as caused_by
      )

      select
        @table_name as table_name,
        nb_duplicated_ids,
        nb_extra_rows,
        nb_identical_ids,
        caused_by,
        if(
          nb_duplicated_ids = 0,
          concat(@table_name, ': no duplicates'),
          concat(
            @table_name, ': ', cast(nb_duplicated_ids as string), ' duplicated IDs (',
            cast(nb_extra_rows as string), ' extra rows)',
            if(caused_by is not null, concat(', caused by ', caused_by), ''),
            if(nb_identical_ids > 0, concat(', ', cast(nb_identical_ids as string), ' IDs with fully identical rows'), '')
          )
        ) as message
      from summary
    """)
    using v_table as table_name;

  end if;
end;
