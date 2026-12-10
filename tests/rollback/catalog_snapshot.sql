-- Prints one md5 per catalog category for schemas public + private, so two database states can
-- be compared exactly (and a difference located by category). Run with -v detail=1 for raw lines.
\pset tuples_only on
\pset format unaligned
create temp table snap (cat text, line text);
insert into snap select 'functions', format('%s(%s) sd=%s cfg=%s vol=%s owner=%s acl=%s src=%s', p.oid::regproc, pg_get_function_identity_arguments(p.oid),
         p.prosecdef, p.proconfig, p.provolatile, pg_get_userbyid(p.proowner), p.proacl, md5(p.prosrc))
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public','private')
   and p.oid not in (select objid from pg_depend where deptype = 'e');
insert into snap select 'policies', format('%s.%s %s perm=%s roles=%s q=%s c=%s', c.relname, po.polname, po.polcmd, po.polpermissive, po.polroles::regrole[],
         pg_get_expr(po.polqual, po.polrelid), pg_get_expr(po.polwithcheck, po.polrelid))
  from pg_policy po join pg_class c on c.oid = po.polrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname in ('public','private');
insert into snap select 'relations', format('%s.%s kind=%s rls=%s force=%s acl=%s opts=%s', n.nspname, c.relname, c.relkind, c.relrowsecurity, c.relforcerowsecurity,
         (select array_agg(x order by x::text) from unnest(c.relacl) x), c.reloptions)
  from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname in ('public','private') and c.relkind in ('r','v','m','S');
insert into snap select 'columns', format('%s.%s %s nn=%s def=%s acl=%s', c.relname, a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull,
         pg_get_expr(d.adbin, d.adrelid), (select array_agg(x order by x::text) from unnest(a.attacl) x))
  from pg_attribute a join pg_class c on c.oid = a.attrelid join pg_namespace n on n.oid = c.relnamespace
  left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
  where n.nspname in ('public','private') and c.relkind in ('r','v') and a.attnum > 0 and not a.attisdropped;
insert into snap select 'constraints', format('%s.%s %s', c.relname, k.conname, pg_get_constraintdef(k.oid))
  from pg_constraint k join pg_class c on c.oid = k.conrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname in ('public','private');
insert into snap select 'triggers', format('%s.%s %s %s', c.relname, t.tgname, t.tgfoid::regproc, t.tgtype)
  from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname in ('public','private') and not t.tgisinternal;
insert into snap select 'indexes', indexdef from pg_indexes where schemaname in ('public','private');
insert into snap select 'enums', format('%s %s', t.typname, (select string_agg(enumlabel, ',' order by enumsortorder) from pg_enum where enumtypid = t.oid))
  from pg_type t join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public' and t.typtype = 'e';
insert into snap select 'default_acl', format('%s %s %s', pg_get_userbyid(defaclrole), defaclobjtype, defaclacl) from pg_default_acl;
insert into snap select 'extensions', extname || ' ' || extversion from pg_extension;
\if :{?detail}
select cat || ' | ' || regexp_replace(line, '\s+', ' ', 'g') from snap order by cat, line;
\else
select c.cat || ' ' || md5(coalesce((select string_agg(line, E'\n' order by line) from snap s where s.cat = c.cat), ''))
from (values ('functions'),('policies'),('relations'),('columns'),('constraints'),('triggers'),('indexes'),('enums'),('default_acl'),('extensions')) c(cat);
\endif
