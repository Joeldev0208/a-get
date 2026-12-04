ALTER TABLE public.empresas
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE public.perfiles_usuario
  ADD COLUMN IF NOT EXISTS email TEXT,
  ADD COLUMN IF NOT EXISTS estado_aprobacion TEXT NOT NULL DEFAULT 'aprobado';

ALTER TABLE public.perfiles_usuario
  ALTER COLUMN rol SET DEFAULT 'empleado';

UPDATE public.perfiles_usuario
SET estado_aprobacion = 'aprobado'
WHERE estado_aprobacion IS NULL;

UPDATE public.perfiles_usuario perfil
SET email = usuario.email
FROM auth.users usuario
WHERE perfil.user_id = usuario.id
  AND perfil.email IS NULL;

ALTER TABLE public.perfiles_usuario
  ALTER COLUMN estado_aprobacion SET DEFAULT 'aprobado',
  ALTER COLUMN estado_aprobacion SET NOT NULL;

CREATE OR REPLACE FUNCTION public.role_has_any(
  p_empresa_id UUID,
  p_roles public.rol_usuario[]
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.perfiles_usuario perfil
    WHERE perfil.empresa_id = p_empresa_id
      AND perfil.user_id = auth.uid()
      AND perfil.activo = TRUE
      AND perfil.estado_aprobacion = 'aprobado'
      AND perfil.rol = ANY (p_roles)
  );
$$;

CREATE OR REPLACE FUNCTION public.current_role_for_company(p_empresa_id UUID)
RETURNS public.rol_usuario
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT perfil.rol
  FROM public.perfiles_usuario perfil
  WHERE perfil.empresa_id = p_empresa_id
    AND perfil.user_id = auth.uid()
    AND perfil.activo = TRUE
    AND perfil.estado_aprobacion = 'aprobado'
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.is_company_manager(p_empresa_id UUID)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT public.role_has_any(p_empresa_id, ARRAY['gerente']::public.rol_usuario[]);
$$;

CREATE OR REPLACE FUNCTION public.current_employee_id(p_empresa_id UUID)
RETURNS UUID
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT empleado.id
  FROM public.empleados empleado
  JOIN public.perfiles_usuario perfil
    ON perfil.empresa_id = empleado.empresa_id
   AND lower(perfil.email) = lower(empleado.email)
  WHERE perfil.user_id = auth.uid()
    AND perfil.empresa_id = p_empresa_id
    AND perfil.activo = TRUE
    AND perfil.estado_aprobacion = 'aprobado'
    AND perfil.rol IN ('empleado', 'empleado_general')
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.has_active_company_profile(p_empresa_id UUID)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.perfiles_usuario perfil
    WHERE perfil.empresa_id = p_empresa_id
      AND perfil.user_id = auth.uid()
      AND perfil.activo = TRUE
      AND perfil.estado_aprobacion = 'aprobado'
  );
$$;

CREATE OR REPLACE FUNCTION public.lookup_company_by_code(p_codigo TEXT)
RETURNS TABLE (
  id UUID,
  nombre TEXT,
  codigo_unico TEXT,
  created_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ
)
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT empresa.id, empresa.nombre, empresa.codigo_unico,
         empresa.created_at, empresa.updated_at
  FROM public.empresas empresa
  WHERE empresa.codigo_unico = upper(trim(p_codigo))
  LIMIT 1;
$$;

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
BEGIN
  IF v_user_id IS NULL OR v_email IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para solicitar acceso.';
  END IF;

  SELECT empresa.id INTO v_empresa_id
  FROM public.empresas empresa
  WHERE empresa.codigo_unico = upper(trim(p_codigo))
  LIMIT 1;

  IF v_empresa_id IS NULL THEN
    RAISE EXCEPTION 'Código de empresa inválido.';
  END IF;

  SELECT perfil.id INTO v_perfil_id
  FROM public.perfiles_usuario perfil
  WHERE perfil.user_id = v_user_id
    AND perfil.empresa_id = v_empresa_id;

  IF v_perfil_id IS NOT NULL THEN
    RAISE EXCEPTION 'Ya existe una solicitud o perfil para esta empresa.';
  END IF;

  INSERT INTO public.perfiles_usuario (
    user_id, empresa_id, rol, activo, nombre, email, estado_aprobacion
  )
  VALUES (
    v_user_id, v_empresa_id, 'empleado', FALSE, v_email, v_email, 'pendiente'
  )
  RETURNING id INTO v_perfil_id;

  RETURN v_perfil_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.approve_company_profile(
  p_perfil_id UUID,
  p_nombre TEXT,
  p_rol public.rol_usuario
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_empresa_id UUID;
BEGIN
  IF trim(coalesce(p_nombre, '')) = '' THEN
    RAISE EXCEPTION 'El nombre es obligatorio.';
  END IF;

  SELECT perfil.empresa_id INTO v_empresa_id
  FROM public.perfiles_usuario perfil
  WHERE perfil.id = p_perfil_id
    AND perfil.estado_aprobacion = 'pendiente'
    AND perfil.activo = FALSE;

  IF v_empresa_id IS NULL OR NOT public.is_company_manager(v_empresa_id) THEN
    RAISE EXCEPTION 'No tienes permiso para aprobar esta solicitud.';
  END IF;

  UPDATE public.perfiles_usuario
  SET nombre = trim(p_nombre),
      rol = p_rol,
      activo = TRUE,
      estado_aprobacion = 'aprobado'
  WHERE id = p_perfil_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.change_company_profile_role(
  p_perfil_id UUID,
  p_rol public.rol_usuario
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_empresa_id UUID;
  v_target_user_id UUID;
  v_current_role public.rol_usuario;
BEGIN
  SELECT perfil.empresa_id INTO v_empresa_id
  FROM public.perfiles_usuario perfil
  WHERE perfil.id = p_perfil_id
    AND perfil.activo = TRUE
    AND perfil.estado_aprobacion = 'aprobado';

  IF v_empresa_id IS NULL OR NOT public.is_company_manager(v_empresa_id) THEN
    RAISE EXCEPTION 'No tienes permiso para cambiar este rol.';
  END IF;

  PERFORM 1
  FROM public.perfiles_usuario perfil
  WHERE perfil.empresa_id = v_empresa_id
  ORDER BY perfil.id
  FOR UPDATE;

  SELECT perfil.user_id, perfil.rol
  INTO v_target_user_id, v_current_role
  FROM public.perfiles_usuario perfil
  WHERE perfil.id = p_perfil_id;

  IF v_target_user_id = auth.uid() AND p_rol <> 'gerente' THEN
    RAISE EXCEPTION 'No puedes cambiar tu propio rol.';
  END IF;

  IF v_current_role = 'gerente' AND p_rol <> 'gerente'
     AND (
       SELECT count(*)
       FROM public.perfiles_usuario perfil
       WHERE perfil.empresa_id = v_empresa_id
         AND perfil.rol = 'gerente'
         AND perfil.activo = TRUE
         AND perfil.estado_aprobacion = 'aprobado'
     ) <= 1
  THEN
    RAISE EXCEPTION 'La empresa debe conservar al menos un gerente.';
  END IF;

  UPDATE public.perfiles_usuario
  SET rol = p_rol
  WHERE id = p_perfil_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.update_my_profile_language(
  p_perfil_id UUID,
  p_idioma TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
  IF p_idioma IS NULL OR p_idioma NOT IN ('es', 'en') THEN
    RAISE EXCEPTION 'Idioma no permitido.';
  END IF;

  UPDATE public.perfiles_usuario
  SET idioma = p_idioma
  WHERE id = p_perfil_id
    AND user_id = auth.uid()
    AND activo = TRUE
    AND estado_aprobacion = 'aprobado';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró un perfil activo para actualizar.';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.list_my_attendance()
RETURNS TABLE (
  id UUID,
  empresa_id UUID,
  empleado_id UUID,
  fecha DATE,
  estado public.estado_asistencia,
  hora_entrada TIME,
  hora_salida TIME,
  created_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ,
  empleados JSONB
)
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT asistencia.id, asistencia.empresa_id, asistencia.empleado_id,
         asistencia.fecha, asistencia.estado, asistencia.hora_entrada,
         asistencia.hora_salida, asistencia.created_at, asistencia.updated_at,
         jsonb_build_object('nombre', empleado.nombre, 'email', empleado.email)
  FROM public.perfiles_usuario perfil
  JOIN public.empleados empleado
    ON empleado.empresa_id = perfil.empresa_id
   AND lower(empleado.email) = lower(perfil.email)
  JOIN public.asistencia asistencia
    ON asistencia.empresa_id = empleado.empresa_id
   AND asistencia.empleado_id = empleado.id
  WHERE perfil.user_id = auth.uid()
    AND perfil.rol IN ('empleado', 'empleado_general')
    AND perfil.activo = TRUE
    AND perfil.estado_aprobacion = 'aprobado'
  ORDER BY asistencia.fecha DESC;
$$;

REVOKE ALL ON FUNCTION public.role_has_any(UUID, public.rol_usuario[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.current_role_for_company(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_company_manager(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.current_employee_id(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.has_active_company_profile(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.lookup_company_by_code(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.request_company_access(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.approve_company_profile(UUID, TEXT, public.rol_usuario) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.change_company_profile_role(UUID, public.rol_usuario) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.update_my_profile_language(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.list_my_attendance() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.role_has_any(UUID, public.rol_usuario[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_role_for_company(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_company_manager(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_employee_id(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.has_active_company_profile(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.lookup_company_by_code(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.request_company_access(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.approve_company_profile(UUID, TEXT, public.rol_usuario) TO authenticated;
GRANT EXECUTE ON FUNCTION public.change_company_profile_role(UUID, public.rol_usuario) TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_my_profile_language(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_my_attendance() TO authenticated;

DO $$
DECLARE
  target_table TEXT;
  policy_record RECORD;
BEGIN
  FOREACH target_table IN ARRAY ARRAY[
    'empresas', 'perfiles_usuario', 'categorias', 'productos', 'clientes',
    'facturas', 'detalles_factura', 'pagos', 'departamentos', 'empleados',
    'asistencia', 'sesiones', 'proyectos', 'tareas', 'comentarios'
  ]
  LOOP
    FOR policy_record IN
      SELECT policyname
      FROM pg_policies
      WHERE schemaname = 'public' AND tablename = target_table
    LOOP
      EXECUTE format('DROP POLICY %I ON public.%I', policy_record.policyname, target_table);
    END LOOP;

    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', target_table);
  END LOOP;
END;
$$;

CREATE POLICY empresa_select ON public.empresas
  FOR SELECT TO authenticated
  USING (
    created_by = auth.uid()
    OR public.has_active_company_profile(id)
  );
CREATE POLICY empresa_insert ON public.empresas
  FOR INSERT TO authenticated
  WITH CHECK (created_by = auth.uid());
CREATE POLICY empresa_update ON public.empresas
  FOR UPDATE TO authenticated
  USING (public.is_company_manager(id))
  WITH CHECK (public.is_company_manager(id));

CREATE POLICY perfil_select ON public.perfiles_usuario
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_company_manager(empresa_id));
CREATE POLICY perfil_insert_initial_manager ON public.perfiles_usuario
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND rol = 'gerente'
    AND activo = TRUE
    AND estado_aprobacion = 'aprobado'
    AND EXISTS (
      SELECT 1 FROM public.empresas empresa
      WHERE empresa.id = empresa_id AND empresa.created_by = auth.uid()
    )
  );

CREATE POLICY categorias_select ON public.categorias
  FOR SELECT TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'inventario', 'ventas', 'cajero_vendedor']::public.rol_usuario[]));
CREATE POLICY categorias_insert ON public.categorias
  FOR INSERT TO authenticated
  WITH CHECK (public.role_has_any(empresa_id, ARRAY['gerente', 'inventario']::public.rol_usuario[]));
CREATE POLICY categorias_update ON public.categorias
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'inventario']::public.rol_usuario[]))
  WITH CHECK (public.role_has_any(empresa_id, ARRAY['gerente', 'inventario']::public.rol_usuario[]));
CREATE POLICY categorias_delete ON public.categorias
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'inventario']::public.rol_usuario[]));

CREATE POLICY productos_select ON public.productos
  FOR SELECT TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'inventario', 'ventas', 'cajero_vendedor']::public.rol_usuario[]));
CREATE POLICY productos_insert ON public.productos
  FOR INSERT TO authenticated
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'inventario']::public.rol_usuario[])
    AND (categoria_id IS NULL OR EXISTS (
      SELECT 1 FROM public.categorias categoria
      WHERE categoria.id = categoria_id AND categoria.empresa_id = empresa_id
    ))
  );
CREATE POLICY productos_update ON public.productos
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'inventario']::public.rol_usuario[]))
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'inventario']::public.rol_usuario[])
    AND (categoria_id IS NULL OR EXISTS (
      SELECT 1 FROM public.categorias categoria
      WHERE categoria.id = categoria_id AND categoria.empresa_id = empresa_id
    ))
  );
CREATE POLICY productos_delete ON public.productos
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'inventario']::public.rol_usuario[]));

CREATE POLICY clientes_select ON public.clientes
  FOR SELECT TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[]));
CREATE POLICY clientes_insert ON public.clientes
  FOR INSERT TO authenticated
  WITH CHECK (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor']::public.rol_usuario[]));
CREATE POLICY clientes_update ON public.clientes
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor']::public.rol_usuario[]))
  WITH CHECK (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor']::public.rol_usuario[]));
CREATE POLICY clientes_delete ON public.clientes
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor']::public.rol_usuario[]));

CREATE POLICY facturas_select ON public.facturas
  FOR SELECT TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[]));
CREATE POLICY facturas_insert ON public.facturas
  FOR INSERT TO authenticated
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[])
    AND EXISTS (
      SELECT 1 FROM public.clientes cliente
      WHERE cliente.id = cliente_id AND cliente.empresa_id = empresa_id
    )
  );
CREATE POLICY facturas_update ON public.facturas
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[]))
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[])
    AND EXISTS (
      SELECT 1 FROM public.clientes cliente
      WHERE cliente.id = cliente_id AND cliente.empresa_id = empresa_id
    )
  );
CREATE POLICY facturas_delete ON public.facturas
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[]));

CREATE POLICY detalles_factura_select ON public.detalles_factura
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.facturas factura
    WHERE factura.id = factura_id
      AND public.role_has_any(factura.empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[])
  ));
CREATE POLICY detalles_factura_insert ON public.detalles_factura
  FOR INSERT TO authenticated
  WITH CHECK (EXISTS (
    SELECT 1 FROM public.facturas factura
    WHERE factura.id = factura_id
      AND public.role_has_any(factura.empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[])
  ));
CREATE POLICY detalles_factura_update ON public.detalles_factura
  FOR UPDATE TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.facturas factura
    WHERE factura.id = factura_id
      AND public.role_has_any(factura.empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[])
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM public.facturas factura
    WHERE factura.id = factura_id
      AND public.role_has_any(factura.empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[])
  ));
CREATE POLICY detalles_factura_delete ON public.detalles_factura
  FOR DELETE TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.facturas factura
    WHERE factura.id = factura_id
      AND public.role_has_any(factura.empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor', 'contabilidad', 'contador']::public.rol_usuario[])
  ));

CREATE POLICY pagos_select ON public.pagos
  FOR SELECT TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'contabilidad', 'contador']::public.rol_usuario[]));
CREATE POLICY pagos_insert ON public.pagos
  FOR INSERT TO authenticated
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'contabilidad', 'contador', 'ventas', 'cajero_vendedor']::public.rol_usuario[])
    AND EXISTS (
      SELECT 1 FROM public.facturas factura
      WHERE factura.id = factura_id AND factura.empresa_id = empresa_id
    )
  );
CREATE POLICY pagos_update ON public.pagos
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'contabilidad', 'contador']::public.rol_usuario[]))
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'contabilidad', 'contador']::public.rol_usuario[])
    AND EXISTS (
      SELECT 1 FROM public.facturas factura
      WHERE factura.id = factura_id AND factura.empresa_id = empresa_id
    )
  );
CREATE POLICY pagos_delete ON public.pagos
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'contabilidad', 'contador']::public.rol_usuario[]));

CREATE POLICY departamentos_select ON public.departamentos
  FOR SELECT TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]));
CREATE POLICY departamentos_insert ON public.departamentos
  FOR INSERT TO authenticated
  WITH CHECK (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]));
CREATE POLICY departamentos_update ON public.departamentos
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]))
  WITH CHECK (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]));
CREATE POLICY departamentos_delete ON public.departamentos
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]));

CREATE POLICY empleados_select ON public.empleados
  FOR SELECT TO authenticated
  USING (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    OR (
      public.role_has_any(empresa_id, ARRAY['empleado', 'empleado_general']::public.rol_usuario[])
      AND id = public.current_employee_id(empresa_id)
    )
  );
CREATE POLICY empleados_insert ON public.empleados
  FOR INSERT TO authenticated
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    AND (departamento_id IS NULL OR EXISTS (
      SELECT 1 FROM public.departamentos departamento
      WHERE departamento.id = departamento_id AND departamento.empresa_id = empresa_id
    ))
  );
CREATE POLICY empleados_update ON public.empleados
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]))
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    AND (departamento_id IS NULL OR EXISTS (
      SELECT 1 FROM public.departamentos departamento
      WHERE departamento.id = departamento_id AND departamento.empresa_id = empresa_id
    ))
  );
CREATE POLICY empleados_delete ON public.empleados
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]));

CREATE POLICY asistencia_select ON public.asistencia
  FOR SELECT TO authenticated
  USING (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    OR (
      public.role_has_any(empresa_id, ARRAY['empleado', 'empleado_general']::public.rol_usuario[])
      AND empleado_id = public.current_employee_id(empresa_id)
    )
  );
CREATE POLICY asistencia_insert ON public.asistencia
  FOR INSERT TO authenticated
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    AND EXISTS (
      SELECT 1 FROM public.empleados empleado
      WHERE empleado.id = empleado_id AND empleado.empresa_id = empresa_id
    )
  );
CREATE POLICY asistencia_update ON public.asistencia
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]))
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    AND EXISTS (
      SELECT 1 FROM public.empleados empleado
      WHERE empleado.id = empleado_id AND empleado.empresa_id = empresa_id
    )
  );
CREATE POLICY asistencia_delete ON public.asistencia
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]));

CREATE POLICY sesiones_select ON public.sesiones
  FOR SELECT TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor']::public.rol_usuario[]));
CREATE POLICY sesiones_insert ON public.sesiones
  FOR INSERT TO authenticated
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor']::public.rol_usuario[])
    AND (usuario_id IS NULL OR EXISTS (
      SELECT 1 FROM public.perfiles_usuario perfil
      WHERE perfil.id = usuario_id AND perfil.empresa_id = empresa_id
    ))
  );
CREATE POLICY sesiones_update ON public.sesiones
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor']::public.rol_usuario[]))
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor']::public.rol_usuario[])
    AND (usuario_id IS NULL OR EXISTS (
      SELECT 1 FROM public.perfiles_usuario perfil
      WHERE perfil.id = usuario_id AND perfil.empresa_id = empresa_id
    ))
  );
CREATE POLICY sesiones_delete ON public.sesiones
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'ventas', 'cajero_vendedor']::public.rol_usuario[]));

CREATE POLICY proyectos_select ON public.proyectos
  FOR SELECT TO authenticated
  USING (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    OR (
      public.role_has_any(empresa_id, ARRAY['empleado', 'empleado_general']::public.rol_usuario[])
      AND EXISTS (
        SELECT 1 FROM public.tareas tarea
        WHERE tarea.proyecto_id = proyectos.id
          AND tarea.empresa_id = proyectos.empresa_id
          AND tarea.asignado_id = public.current_employee_id(proyectos.empresa_id)
      )
    )
  );
CREATE POLICY proyectos_insert ON public.proyectos
  FOR INSERT TO authenticated
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    AND (responsable_id IS NULL OR EXISTS (
      SELECT 1 FROM public.empleados empleado
      WHERE empleado.id = responsable_id AND empleado.empresa_id = empresa_id
    ))
  );
CREATE POLICY proyectos_update ON public.proyectos
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]))
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    AND (responsable_id IS NULL OR EXISTS (
      SELECT 1 FROM public.empleados empleado
      WHERE empleado.id = responsable_id AND empleado.empresa_id = empresa_id
    ))
  );
CREATE POLICY proyectos_delete ON public.proyectos
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]));

CREATE POLICY tareas_select ON public.tareas
  FOR SELECT TO authenticated
  USING (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    OR (
      public.role_has_any(empresa_id, ARRAY['empleado', 'empleado_general']::public.rol_usuario[])
      AND asignado_id = public.current_employee_id(empresa_id)
    )
  );
CREATE POLICY tareas_insert ON public.tareas
  FOR INSERT TO authenticated
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    AND EXISTS (
      SELECT 1 FROM public.proyectos proyecto
      WHERE proyecto.id = proyecto_id AND proyecto.empresa_id = empresa_id
    )
    AND (asignado_id IS NULL OR EXISTS (
      SELECT 1 FROM public.empleados empleado
      WHERE empleado.id = asignado_id AND empleado.empresa_id = empresa_id
    ))
  );
CREATE POLICY tareas_update ON public.tareas
  FOR UPDATE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]))
  WITH CHECK (
    public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
    AND EXISTS (
      SELECT 1 FROM public.proyectos proyecto
      WHERE proyecto.id = proyecto_id AND proyecto.empresa_id = empresa_id
    )
    AND (asignado_id IS NULL OR EXISTS (
      SELECT 1 FROM public.empleados empleado
      WHERE empleado.id = asignado_id AND empleado.empresa_id = empresa_id
    ))
  );
CREATE POLICY tareas_delete ON public.tareas
  FOR DELETE TO authenticated
  USING (public.role_has_any(empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[]));

CREATE POLICY comentarios_select ON public.comentarios
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1
    FROM public.tareas tarea
    WHERE tarea.id = tarea_id
      AND (
        public.role_has_any(tarea.empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
        OR (
          public.role_has_any(tarea.empresa_id, ARRAY['empleado', 'empleado_general']::public.rol_usuario[])
          AND tarea.asignado_id = public.current_employee_id(tarea.empresa_id)
        )
      )
  ));
CREATE POLICY comentarios_insert ON public.comentarios
  FOR INSERT TO authenticated
  WITH CHECK (EXISTS (
    SELECT 1
    FROM public.tareas tarea
    WHERE tarea.id = tarea_id
      AND public.role_has_any(tarea.empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
      AND (autor_id IS NULL OR EXISTS (
        SELECT 1 FROM public.empleados empleado
        WHERE empleado.id = autor_id AND empleado.empresa_id = tarea.empresa_id
      ))
  ));
CREATE POLICY comentarios_update ON public.comentarios
  FOR UPDATE TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.tareas tarea
    WHERE tarea.id = tarea_id
      AND public.role_has_any(tarea.empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
      AND (autor_id IS NULL OR EXISTS (
        SELECT 1 FROM public.empleados empleado
        WHERE empleado.id = autor_id AND empleado.empresa_id = tarea.empresa_id
      ))
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM public.tareas tarea
    WHERE tarea.id = tarea_id
      AND public.role_has_any(tarea.empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
      AND (autor_id IS NULL OR EXISTS (
        SELECT 1 FROM public.empleados empleado
        WHERE empleado.id = autor_id AND empleado.empresa_id = tarea.empresa_id
      ))
  ));
CREATE POLICY comentarios_delete ON public.comentarios
  FOR DELETE TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.tareas tarea
    WHERE tarea.id = tarea_id
      AND public.role_has_any(tarea.empresa_id, ARRAY['gerente', 'rrhh']::public.rol_usuario[])
  ));
