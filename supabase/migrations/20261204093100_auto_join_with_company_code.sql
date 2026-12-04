CREATE OR REPLACE FUNCTION public.request_company_access(p_codigo TEXT)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_email TEXT := auth.jwt() ->> 'email';
  v_empresa_id UUID;
  v_perfil_id UUID;
  v_activo BOOLEAN;
  v_estado TEXT;
  v_codigo TEXT := upper(regexp_replace(coalesce(p_codigo, ''), '[[:space:]]+', '', 'g'));
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para unirte a una empresa.';
  END IF;

  IF v_codigo = '' THEN
    RAISE EXCEPTION 'Código de empresa inválido.';
  END IF;

  SELECT empresa.id INTO v_empresa_id
  FROM public.empresas empresa
  WHERE upper(regexp_replace(empresa.codigo_unico, '[[:space:]]+', '', 'g')) = v_codigo
  LIMIT 1;

  IF v_empresa_id IS NULL THEN
    RAISE EXCEPTION 'Código de empresa inválido.';
  END IF;

  INSERT INTO public.perfiles_usuario (
    user_id, empresa_id, rol, activo, nombre, email, estado_aprobacion
  )
  VALUES (
    v_user_id,
    v_empresa_id,
    'empleado',
    TRUE,
    coalesce(auth.jwt() -> 'user_metadata' ->> 'nombre', v_email, 'Empleado'),
    v_email,
    'aprobado'
  )
  ON CONFLICT (user_id, empresa_id) DO UPDATE
  SET rol = CASE
        WHEN perfiles_usuario.estado_aprobacion = 'pendiente' THEN 'empleado'::public.rol_usuario
        ELSE perfiles_usuario.rol
      END,
      activo = CASE
        WHEN perfiles_usuario.estado_aprobacion = 'pendiente' THEN TRUE
        ELSE perfiles_usuario.activo
      END,
      estado_aprobacion = CASE
        WHEN perfiles_usuario.estado_aprobacion = 'pendiente' THEN 'aprobado'
        ELSE perfiles_usuario.estado_aprobacion
      END
  RETURNING id, activo, estado_aprobacion INTO v_perfil_id, v_activo, v_estado;

  IF NOT v_activo OR v_estado <> 'aprobado' THEN
    RAISE EXCEPTION 'Este perfil está inactivo. Contacta al gerente de la empresa.';
  END IF;

  RETURN v_perfil_id;
END;
$$;
