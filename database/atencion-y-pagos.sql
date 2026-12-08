-- =====================================================
-- Atención y pago de las citas
--   HU-13 Validar estado de citas: una cita atendida ya no se puede modificar
--   HU-14 Marcar cita como atendida
--   HU-15 Validar cita atendida (la verificación la hace la API)
--   HU-16 Registrar pagos
--
-- Requiere la tabla citas: ejecuta antes database/citas.sql.
-- Cómo aplicarlo: Supabase -> SQL Editor -> pegar este archivo -> Run.
-- Se puede ejecutar más de una vez sin problema.
-- =====================================================

-- HU-14: además de Reservada y Cancelada, una cita puede quedar Atendida
ALTER TABLE citas DROP CONSTRAINT IF EXISTS cita_estado_check;
ALTER TABLE citas ADD CONSTRAINT cita_estado_check
  CHECK (estado IN ('Reservada', 'Atendida', 'Cancelada'));

-- Una cita atendida sigue ocupando su horario: solo las canceladas lo dejan libre.
-- (Antes solo contaban las reservadas: al marcar una cita como atendida,
-- otro cliente podía reservar encima de ella.)
ALTER TABLE citas DROP CONSTRAINT IF EXISTS cita_barbero_sin_superposicion;
ALTER TABLE citas ADD CONSTRAINT cita_barbero_sin_superposicion EXCLUDE USING gist (
  id_barbero WITH =,
  tsrange(fecha + hora_inicio, fecha + hora_fin) WITH &&
) WHERE (estado <> 'Cancelada');

ALTER TABLE citas DROP CONSTRAINT IF EXISTS cita_cliente_sin_superposicion;
ALTER TABLE citas ADD CONSTRAINT cita_cliente_sin_superposicion EXCLUDE USING gist (
  id_cliente WITH =,
  tsrange(fecha + hora_inicio, fecha + hora_fin) WITH &&
) WHERE (estado <> 'Cancelada');

-- HU-13: la base de datos rechaza cualquier cambio o borrado de una cita atendida,
-- venga de la API o de otro lugar (código de error 23001 = restrict_violation)
CREATE OR REPLACE FUNCTION impedir_cambios_cita_atendida()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'La cita % ya fue atendida y no se puede modificar', OLD.id_cita
    USING ERRCODE = 'restrict_violation';
END;
$$;

DROP TRIGGER IF EXISTS cita_atendida_no_se_modifica ON citas;
CREATE TRIGGER cita_atendida_no_se_modifica
  BEFORE UPDATE OR DELETE ON citas
  FOR EACH ROW
  WHEN (OLD.estado = 'Atendida')
  EXECUTE FUNCTION impedir_cambios_cita_atendida();

-- HU-16: un pago por cita, con valor mayor que cero y un método conocido.
-- La API además exige que la cita esté atendida y que el valor sea el precio del servicio.
CREATE TABLE IF NOT EXISTS pagos (
  id_pago          SERIAL PRIMARY KEY,
  id_cita          INTEGER NOT NULL REFERENCES citas (id_cita),
  valor            NUMERIC(10, 2) NOT NULL,
  metodo_pago      VARCHAR(20) NOT NULL,
  id_administrador INTEGER NOT NULL REFERENCES usuarios (id_usuario),   -- quién lo registró
  fecha_pago       TIMESTAMPTZ NOT NULL DEFAULT now(),   -- con zona horaria: el navegador la muestra en hora local

  CONSTRAINT pago_unico_por_cita UNIQUE (id_cita),
  CONSTRAINT pago_valor_positivo CHECK (valor > 0),
  CONSTRAINT pago_metodo_check CHECK (metodo_pago IN ('Efectivo', 'Tarjeta', 'Transferencia'))
);
