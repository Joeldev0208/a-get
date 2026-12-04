import { supabase } from "@/lib/supabase";
import type { Empresa, EmpresaInput, PerfilUsuario, PerfilUsuarioInput, RolUsuario } from "@/lib/types/empresa";

function generarCodigoUnico(): string {
  const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
  let codigo = "";
  for (let i = 0; i < 6; i++) {
    codigo += chars.charAt(Math.floor(Math.random() * chars.length));
  }
  return `AGET-${codigo}`;
}

export async function crearEmpresa(data: EmpresaInput): Promise<Empresa> {
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError) throw new Error(`Error al obtener usuario: ${userError.message}`);
  if (!user) throw new Error("Debes iniciar sesión para crear una empresa.");

  const codigo_unico = generarCodigoUnico();

  const { data: empresa, error } = await supabase
    .from("empresas")
    .insert({ nombre: data.nombre, codigo_unico, created_by: user.id })
    .select()
    .single();

  if (error) throw new Error(`Error al crear empresa: ${error.message}`);
  return empresa;
}

export async function obtenerEmpresa(id: string): Promise<Empresa | null> {
  const { data } = await supabase.from("empresas").select("*").eq("id", id).single();
  return data;
}

export async function obtenerEmpresaPorCodigo(codigo: string): Promise<Empresa | null> {
  const { data, error } = await supabase.rpc("lookup_company_by_code", {
    p_codigo: codigo,
  });
  if (error) throw new Error(`Error al buscar empresa: ${error.message}`);
  return data?.[0] ?? null;
}

export async function crearPerfil(data: PerfilUsuarioInput): Promise<PerfilUsuario> {
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError) throw new Error(`Error al obtener usuario: ${userError.message}`);

  const { data: perfil, error } = await supabase
    .from("perfiles_usuario")
    .insert({ ...data, email: data.email ?? user?.email ?? null })
    .select("*, empresas(nombre, codigo_unico)")
    .single();

  if (error) throw new Error(`Error al crear perfil: ${error.message}`);
  return perfil;
}

export async function obtenerPerfilActual(): Promise<PerfilUsuario | null> {
  let userId: string | null = null;

  try {
    const { data: { session } } = await supabase.auth.getSession();
    userId = session?.user?.id || null;
  } catch (e) {
    console.warn("[obtenerPerfilActual] getSession falló:", e);
  }

  if (!userId) {
    try {
      const { data: { user } } = await supabase.auth.getUser();
      userId = user?.id || null;
    } catch (e) {
      console.error("[obtenerPerfilActual] getUser() falló:", e);
      return null;
    }
  }

  if (!userId) return null;

  const { data, error } = await supabase
    .from("perfiles_usuario")
    .select("*, empresas(nombre, codigo_unico)")
    .eq("user_id", userId)
    .eq("activo", true)
    .eq("estado_aprobacion", "aprobado")
    .maybeSingle();

  if (data && !error) return data;

  if (error?.code !== "PGRST116") {
    console.error("[obtenerPerfilActual] Error inesperado:", error);
  }

  return null;
}

export async function listarPerfiles(empresaId: string): Promise<PerfilUsuario[]> {
  const { data, error } = await supabase
    .from("perfiles_usuario")
    .select("*, empresas(nombre, codigo_unico)")
    .eq("empresa_id", empresaId)
    .order("created_at", { ascending: false });

  if (error) throw new Error(`Error al listar perfiles: ${error.message}`);
  return data || [];
}

export async function actualizarRol(perfilId: string, rol: RolUsuario): Promise<void> {
  const { error } = await supabase.rpc("change_company_profile_role", {
    p_perfil_id: perfilId,
    p_rol: rol,
  });
  if (error) throw new Error(`Error al actualizar rol: ${error.message}`);
}

export async function aprobarPerfilUsuario(
  perfilId: string,
  nombre: string,
  rol: RolUsuario
): Promise<void> {
  const { error } = await supabase.rpc("approve_company_profile", {
    p_perfil_id: perfilId,
    p_nombre: nombre.trim(),
    p_rol: rol,
  });
  if (error) throw new Error(`Error al aprobar perfil: ${error.message}`);
}

export async function actualizarIdiomaUsuario(perfilId: string, idioma: string): Promise<void> {
  const { error } = await supabase
    .from("perfiles_usuario")
    .update({ idioma })
    .eq("id", perfilId);

  if (error) throw new Error(`Error al actualizar idioma: ${error.message}`);
}

export async function obtenerIdiomaUsuario(perfilId: string): Promise<string | null> {
  const { data, error } = await supabase
    .from("perfiles_usuario")
    .select("idioma")
    .eq("id", perfilId)
    .maybeSingle();

  if (error) return null;
  return data?.idioma ?? null;
}

export async function buscarPerfilActual(): Promise<PerfilUsuario | null> {
  const { data: { session } } = await supabase.auth.getSession();
  const userId = session?.user?.id;
  if (!userId) return null;

  const { data, error } = await supabase
    .from("perfiles_usuario")
    .select("*, empresas(nombre, codigo_unico)")
    .eq("user_id", userId)
    .eq("activo", true)
    .eq("estado_aprobacion", "aprobado")
    .maybeSingle();

  if (error && error.code !== "PGRST116") {
    console.error("[buscarPerfilActual] Error:", error);
  }

  return data || null;
}

export async function actualizarEmpresa(id: string, data: Partial<EmpresaInput>): Promise<void> {
  const { error } = await supabase.from("empresas").update(data).eq("id", id);
  if (error) throw new Error(`Error al actualizar empresa: ${error.message}`);
}

export async function unirseAEmpresa(codigo: string, userId: string): Promise<PerfilUsuario> {
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError) throw new Error(`Error al obtener usuario: ${userError.message}`);
  if (!user || user.id !== userId) {
    throw new Error("No se pudo verificar el usuario que solicita acceso.");
  }

  const { data: perfilId, error } = await supabase.rpc("request_company_access", {
    p_codigo: codigo,
  });
  if (error) throw new Error(`Error al solicitar acceso: ${error.message}`);
  if (!perfilId) throw new Error("No se pudo crear la solicitud de acceso.");

  const { data: perfil, error: profileError } = await supabase
    .from("perfiles_usuario")
    .select("*, empresas(nombre, codigo_unico)")
    .eq("id", perfilId)
    .single();
  if (profileError) throw new Error(`Error al cargar la solicitud: ${profileError.message}`);
  return perfil;
}

export async function buscarSolicitudPendiente(): Promise<PerfilUsuario | null> {
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError) throw new Error(`Error al obtener usuario: ${userError.message}`);
  if (!user) return null;

  const { data, error } = await supabase
    .from("perfiles_usuario")
    .select("*, empresas(nombre, codigo_unico)")
    .eq("user_id", user.id)
    .eq("estado_aprobacion", "pendiente")
    .maybeSingle();

  if (error) throw new Error(`Error al consultar solicitud: ${error.message}`);
  return data;
}
