-- Finds duplicated IDs in a table and lists the columns that differ between the duplicated rows.
-- Returns one line per duplicated ID.
-- p_table : the table to check, e.g. 'my_project.my_dataset.my_table'
-- p_id    : the column that should be unique
create or replace procedure `my_project.my_dataset.find_duplicate_causes`(p_table string, p_id string)
begin
  declare v_table string default replace(p_table, '`', '');
  declare v_dataset string default regexp_extract(v_table, r'^(.*)\.[^.]+$');
  declare v_name string default regexp_extract(v_table, r'([^.]+)$');
  declare v_columns string;

  if v_dataset is null then
    raise using message = 'p_table must include the dataset, e.g. my_dataset.my_table';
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

  -- 2. Find the duplicated IDs and the columns that differ
  execute immediate format("""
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

    select
      i.id_value,
      i.nb_rows,
      coalesce(string_agg(c.column_name, ', ' order by c.column_name), 'fully identical rows') as caused_by,
      string_agg(concat(c.column_name, ': ', c.differing_values), '\\n' order by c.column_name) as differences
    from ids i
    left join causes c on c.id_value = i.id_value
    group by i.id_value, i.nb_rows
    order by i.nb_rows desc, i.id_value
  """, v_table, p_id, p_id, p_id, v_columns);
end;
