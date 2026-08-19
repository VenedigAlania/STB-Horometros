create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create table if not exists public."tbUsuarios" (
  "Codigo" text primary key check ("Codigo" ~ '^[0-9]{8}$'),
  "Nombre" text not null,
  "Rol" text not null default 'TECNICO' check ("Rol" in ('ADMIN','TECNICO','SUPERVISOR')),
  "Contrasena" text not null,
  "Numero" text not null default '',
  "Activo" boolean not null default true,
  "EsDemo" boolean not null default false,
  "CreadoEn" timestamptz not null default now()
);

create or replace function public.hash_usuario_password()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if (tg_op = 'INSERT' or new."Contrasena" is distinct from old."Contrasena")
     and new."Contrasena" not like '$2%' then
    new."Contrasena" := extensions.crypt(new."Contrasena", extensions.gen_salt('bf'));
  end if;
  new."Rol" := upper(new."Rol");
  return new;
end;
$$;

drop trigger if exists trg_hash_usuario_password on public."tbUsuarios";
create trigger trg_hash_usuario_password
before insert or update of "Contrasena", "Rol" on public."tbUsuarios"
for each row execute function public.hash_usuario_password();

create or replace function public.autenticar_usuario(p_codigo text, p_contrasena text)
returns table ("Codigo" text, "Nombre" text, "Rol" text, "Numero" text, "Activo" boolean)
language sql
security definer
set search_path = public, extensions
as $$
  select u."Codigo", u."Nombre", u."Rol", u."Numero", u."Activo"
  from public."tbUsuarios" u
  where u."Codigo" = p_codigo
    and u."Activo" = true
    and u."Contrasena" = extensions.crypt(p_contrasena, u."Contrasena")
  limit 1;
$$;

revoke all on function public.autenticar_usuario(text, text) from public;
grant execute on function public.autenticar_usuario(text, text) to service_role;

create table if not exists public."tbEquipos" (
  "EquipoID" text primary key,
  "DescripcionEquipo" text not null,
  "Area" text not null default '',
  "Marca" text not null default '',
  "Modelo" text not null default '',
  "Serie" text not null default '',
  "HorometroBase" numeric not null default 0,
  "FechaBase" date,
  "FactorCompensacion" numeric not null default 0,
  "CicloBaseHorometro" numeric not null default 0,
  "HitosHoras" text not null default '2000,4000,8000,16000,32000',
  "PromedioDiarioManual" numeric,
  "UsarPromedioManual" boolean not null default false,
  "Activo" boolean not null default true,
  "Notas" text not null default '',
  "EsDemo" boolean not null default false
);

create table if not exists public."tbHitosEquipo" (
  "HitoEquipoID" text primary key,
  "EquipoID" text not null references public."tbEquipos"("EquipoID") on update cascade on delete cascade,
  "Horas" numeric not null check ("Horas" > 0),
  "Nombre" text not null default '',
  "Orden" integer,
  "Activo" boolean not null default true,
  "EsDemo" boolean not null default false,
  unique ("EquipoID", "Horas")
);

create table if not exists public."tbLecturasHorometro" (
  "LecturaID" text primary key,
  "FechaHora" timestamptz not null default now(),
  "Fecha" date not null default current_date,
  "UsuarioID" text references public."tbUsuarios"("Codigo") on update cascade,
  "UsuarioNombre" text not null default '',
  "EquipoID" text not null references public."tbEquipos"("EquipoID") on update cascade on delete restrict,
  "DescripcionEquipo" text not null default '',
  "HorometroActual" numeric not null check ("HorometroActual" >= 0),
  "HorometroAjustado" numeric not null check ("HorometroAjustado" >= 0),
  "Observacion" text not null default '',
  "EsUltimo" boolean not null default false,
  "EditadoPor" text not null default '',
  "EditadoEn" timestamptz,
  "EditNote" text not null default '',
  "EsDemo" boolean not null default false
);

create index if not exists idx_lecturas_equipo_fecha
on public."tbLecturasHorometro" ("EquipoID", "FechaHora" desc);

drop index if exists public.idx_lecturas_ultimo_equipo;
create index idx_lecturas_ultimo_equipo
on public."tbLecturasHorometro" ("EquipoID") where "EsUltimo" = true;

create table if not exists public."tbCompensacionesHorometro" (
  "CompensacionID" text primary key,
  "Fecha" date not null,
  "EquipoID" text not null references public."tbEquipos"("EquipoID") on update cascade on delete restrict,
  "HorometroAnterior" numeric not null,
  "HorometroNuevo" numeric not null,
  "FactorCompensacion" numeric not null,
  "Motivo" text not null default '',
  "UsuarioID" text references public."tbUsuarios"("Codigo") on update cascade,
  "EsDemo" boolean not null default false
);

create table if not exists public."tbServiciosMantenimiento" (
  "ServicioID" text primary key,
  "Fecha" date not null,
  "EquipoID" text not null references public."tbEquipos"("EquipoID") on update cascade on delete restrict,
  "HitoHoras" numeric not null,
  "HorometroServicio" numeric not null,
  "Descripcion" text not null default '',
  "UsuarioID" text references public."tbUsuarios"("Codigo") on update cascade,
  "EsDemo" boolean not null default false
);

create table if not exists public."tbContactosWhatsApp" (
  "ContactoID" text primary key,
  "Nombre" text not null,
  "NumeroWhatsApp" text not null,
  "RecibeAlerta30" boolean not null default true,
  "RecibePeligro10" boolean not null default true,
  "RecibePeligro7" boolean not null default true,
  "Activo" boolean not null default true,
  "EsDemo" boolean not null default false
);

create table if not exists public."tbNotificacionesWhatsApp" (
  "NotificacionID" text primary key,
  "FechaHora" timestamptz not null default now(),
  "EquipoID" text not null references public."tbEquipos"("EquipoID") on update cascade on delete restrict,
  "HitoHoras" numeric not null,
  "DiasAntes" integer not null,
  "Estado" text not null check ("Estado" in ('ALERTA','PELIGRO')),
  "Mensaje" text not null,
  "Contactos" text not null default '',
  "Enviado" boolean not null default false,
  "RespuestaProveedor" text not null default '',
  "EsDemo" boolean not null default false,
  unique ("EquipoID", "HitoHoras", "DiasAntes")
);

create table if not exists public."tbConfiguracion" (
  "Clave" text primary key,
  "Valor" text not null,
  "Descripcion" text not null default '',
  "EsDemo" boolean not null default false
);

alter table public."tbUsuarios" enable row level security;
alter table public."tbEquipos" enable row level security;
alter table public."tbHitosEquipo" enable row level security;
alter table public."tbLecturasHorometro" enable row level security;
alter table public."tbCompensacionesHorometro" enable row level security;
alter table public."tbServiciosMantenimiento" enable row level security;
alter table public."tbContactosWhatsApp" enable row level security;
alter table public."tbNotificacionesWhatsApp" enable row level security;
alter table public."tbConfiguracion" enable row level security;

insert into public."tbUsuarios" ("Codigo", "Nombre", "Rol", "Contrasena", "Activo", "EsDemo")
values ('12345678', 'Administrador de prueba', 'ADMIN', '12345678', true, true)
on conflict ("Codigo") do nothing;

insert into public."tbConfiguracion" ("Clave", "Valor", "Descripcion") values
  ('DiasAlerta', '30', 'Dias para alerta preventiva'),
  ('DiasPeligro1', '10', 'Dias para peligro'),
  ('DiasPeligro2', '7', 'Dias para peligro final')
on conflict ("Clave") do nothing;
