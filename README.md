# WaterMind

Aplicación web para llevar un registro personal de hidratación. Incluye acceso y creación de cuenta con Supabase Auth, registros por usuario protegidos con Row Level Security, resumen diario, historial, estadísticas y exportación CSV.

## Requisitos

- Node.js 20.19+ o 22.12+
- Un proyecto Supabase

## Desarrollo local

```sh
npm install
cp .env.example .env.local
npm run dev
```

Completa `.env.local` con la URL de Supabase y la clave pública/publishable (`anon`):

```env
VITE_SUPABASE_URL=https://<project-ref>.supabase.co
VITE_SUPABASE_ANON_KEY=<publishable-or-anon-key>
```

No pongas una clave `service_role` en variables `VITE_*` ni en el navegador.

## Base de datos y autenticación

En producción, aplica `supabase/migrations/202612010001_shared_project.sql` y luego `supabase/migrations/202612010002_watermind_schema.sql` en el proyecto existente `guatec-production`. Las tablas `watermind.water_user` y `watermind.water_drink_entry` usan políticas RLS por `auth.uid()`. En una instalación anterior de WaterMind, las migraciones conservan las filas existentes, incluidos los recordatorios históricos si existen.

Para el acceso desde el navegador, la Data API debe exponer únicamente `watermind`. Las tablas de GuaTec y Sober quedan fuera de ese esquema.

La función `water_ensure_profile` crea un perfil al entrar a WaterMind por primera vez. La eliminación desde Ajustes borra el perfil y los registros de WaterMind y conserva la identidad compartida de Supabase Auth. Agrega los dominios de WaterMind a las URL de redirección permitidas en Supabase Auth para la confirmación por correo y la recuperación de contraseña.

## Despliegue web

En el proyecto `water-mind` de Vercel, define `VITE_SUPABASE_URL` y `VITE_SUPABASE_ANON_KEY` antes de compilar. `vercel.json` conserva el enrutamiento de la SPA. Supabase gestiona la autenticación y persistencia.

## Verificación

```sh
npm run lint
npm test
npm run build
```
