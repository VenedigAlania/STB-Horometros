-- Ejecutar despues de schema.sql solo si se desean datos de demostracion.

insert into public."tbEquipos"
  ("EquipoID", "DescripcionEquipo", "Area", "HorometroBase", "CicloBaseHorometro", "Activo", "EsDemo")
values
  ('CO01', 'Compresor IR1', 'Compresores', 40000, 40000, true, true),
  ('CO02', 'Compresor IR2', 'Compresores', 12000, 12000, true, true),
  ('GE01', 'Grupo electrogeno 1', 'Generacion', 0, 0, true, true)
on conflict ("EquipoID") do update set
  "DescripcionEquipo" = excluded."DescripcionEquipo",
  "Area" = excluded."Area",
  "HorometroBase" = excluded."HorometroBase",
  "CicloBaseHorometro" = excluded."CicloBaseHorometro",
  "Activo" = excluded."Activo",
  "EsDemo" = excluded."EsDemo";

insert into public."tbHitosEquipo"
  ("HitoEquipoID", "EquipoID", "Horas", "Nombre", "Orden", "Activo", "EsDemo")
select
  'DEMO-H-' || e."EquipoID" || '-' || h.horas,
  e."EquipoID",
  h.horas,
  'Servicio ' || h.horas || ' h',
  h.orden,
  true,
  true
from public."tbEquipos" e
cross join (values
  (2000::numeric, 1),
  (4000::numeric, 2),
  (8000::numeric, 3),
  (16000::numeric, 4),
  (32000::numeric, 5)
) as h(horas, orden)
where e."EquipoID" in ('CO01', 'CO02', 'GE01')
on conflict ("EquipoID", "Horas") do update set
  "Nombre" = excluded."Nombre",
  "Orden" = excluded."Orden",
  "Activo" = true,
  "EsDemo" = true;

with lecturas("EquipoID", "DescripcionEquipo", posicion, horometro) as (
  values
    ('CO01','Compresor IR1',1,40520::numeric),
    ('CO01','Compresor IR1',2,40780::numeric),
    ('CO01','Compresor IR1',3,41020::numeric),
    ('CO01','Compresor IR1',4,41240::numeric),
    ('CO01','Compresor IR1',5,41490::numeric),
    ('CO01','Compresor IR1',6,41750::numeric),
    ('CO02','Compresor IR2',1,14500::numeric),
    ('CO02','Compresor IR2',2,14800::numeric),
    ('CO02','Compresor IR2',3,15100::numeric),
    ('CO02','Compresor IR2',4,15400::numeric),
    ('CO02','Compresor IR2',5,15700::numeric),
    ('CO02','Compresor IR2',6,15910::numeric),
    ('GE01','Grupo electrogeno 1',1,4300::numeric),
    ('GE01','Grupo electrogeno 1',2,4680::numeric),
    ('GE01','Grupo electrogeno 1',3,5050::numeric),
    ('GE01','Grupo electrogeno 1',4,5410::numeric),
    ('GE01','Grupo electrogeno 1',5,5750::numeric),
    ('GE01','Grupo electrogeno 1',6,6100::numeric)
), preparadas as (
  select
    'DEMO-' || "EquipoID" || '-' || lpad(posicion::text, 2, '0') as "LecturaID",
    (date_trunc('month', current_date) - ((6 - posicion) || ' months')::interval + interval '14 days 08 hours') as "FechaHora",
    (date_trunc('month', current_date) - ((6 - posicion) || ' months')::interval + interval '14 days')::date as "Fecha",
    '12345678'::text as "UsuarioID",
    'Administrador de prueba'::text as "UsuarioNombre",
    "EquipoID",
    "DescripcionEquipo",
    horometro as "HorometroActual",
    horometro as "HorometroAjustado",
    case when posicion = 6 then 'Lectura de prueba vigente' else 'Dato historico de prueba' end as "Observacion",
    posicion = 6 as "EsUltimo",
    true as "EsDemo"
  from lecturas
)
insert into public."tbLecturasHorometro"
  ("LecturaID", "FechaHora", "Fecha", "UsuarioID", "UsuarioNombre", "EquipoID", "DescripcionEquipo", "HorometroActual", "HorometroAjustado", "Observacion", "EsUltimo", "EsDemo")
select * from preparadas
on conflict ("LecturaID") do update set
  "FechaHora" = excluded."FechaHora",
  "Fecha" = excluded."Fecha",
  "HorometroActual" = excluded."HorometroActual",
  "HorometroAjustado" = excluded."HorometroAjustado",
  "Observacion" = excluded."Observacion",
  "EsUltimo" = excluded."EsUltimo",
  "EsDemo" = true;

insert into public."tbContactosWhatsApp"
  ("ContactoID", "Nombre", "NumeroWhatsApp", "Activo", "EsDemo")
values ('DEMO-W-01', 'Contacto de prueba', '51900000000', true, true)
on conflict ("ContactoID") do nothing;
