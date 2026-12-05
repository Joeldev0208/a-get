// ============================================================
// Empresa y Roles
// ============================================================

import type { TFunction } from "i18next";

export type RolUsuario =
  | "gerente"
  | "contabilidad"
  | "ventas"
  | "contador"
  | "cajero_vendedor"
  | "inventario"
  | "rrhh"
  | "empleado"
  | "empleado_general";

export type EstadoAprobacion = "pendiente" | "aprobado";

export type ModuloEmpresa =
  | "empresa"
  | "usuarios"
  | "empleados"
  | "asistencia"
  | "inventario"
  | "pos"
  | "clientes"
  | "facturas"
  | "pagos"
  | "sesiones"
  | "tareas";

type RolCanonico = "gerente" | "contabilidad" | "ventas" | "inventario" | "rrhh" | "empleado";

const permisosPorRol: Record<RolCanonico, ModuloEmpresa[]> = {
  gerente: ["empresa", "usuarios", "empleados", "asistencia", "inventario", "pos", "clientes", "facturas", "pagos", "sesiones", "tareas"],
  contabilidad: ["facturas", "pagos"],
  ventas: ["pos", "clientes", "facturas", "sesiones"],
  inventario: ["inventario"],
  rrhh: ["empleados", "asistencia", "tareas"],
  empleado: ["asistencia", "tareas"],
};

const rolCanonico: Record<RolUsuario, RolCanonico> = {
  gerente: "gerente",
  contabilidad: "contabilidad",
  ventas: "ventas",
  inventario: "inventario",
  rrhh: "rrhh",
  empleado: "empleado",
  contador: "contabilidad",
  cajero_vendedor: "ventas",
  empleado_general: "empleado",
};

export function tieneAccesoModulo(rol: RolUsuario, modulo: ModuloEmpresa): boolean {
  return permisosPorRol[rolCanonico[rol]].includes(modulo);
}

export function esRolEmpleado(rol: RolUsuario): boolean {
  return rol === "empleado" || rol === "empleado_general";
}

const rutasPorModulo: [string, ModuloEmpresa][] = [
  ["/configuracion/usuarios", "usuarios"],
  ["/configuracion/empresa", "empresa"],
  ["/rrhh/empleados", "empleados"],
  ["/rrhh/departamentos", "empleados"],
  ["/rrhh/asistencia", "asistencia"],
  ["/inventario", "inventario"],
  ["/ventas/pos", "pos"],
  ["/ventas/clientes", "clientes"],
  ["/ventas/facturas", "facturas"],
  ["/ventas/pagos", "pagos"],
  ["/sesiones", "sesiones"],
  ["/tareas", "tareas"],
  ["/proyectos", "tareas"],
];

export function puedeAccederRuta(rol: RolUsuario, ruta: string): boolean {
  if (
    esRolEmpleado(rol) &&
    (ruta.startsWith("/proyectos/kanban") || ruta.startsWith("/tareas/tablero"))
  ) return false;
  const acceso = rutasPorModulo.find(([prefijo]) => ruta.startsWith(prefijo));
  return !acceso || tieneAccesoModulo(rol, acceso[1]);
}

export interface Empresa {
  id: string;
  nombre: string;
  codigo_unico: string;
  created_at: string;
  updated_at: string;
}

export interface EmpresaInput {
  nombre: string;
}

export interface PerfilUsuario {
  id: string;
  user_id: string;
  empresa_id: string;
  rol: RolUsuario;
  activo: boolean;
  email?: string | null;
  nombre?: string;
  estado_aprobacion: EstadoAprobacion;
  idioma?: string;
  created_at: string;
  updated_at: string;
  empresas?: { nombre: string; codigo_unico: string } | null;
}

export interface PerfilUsuarioInput {
  user_id: string;
  empresa_id: string;
  rol: RolUsuario;
  activo?: boolean;
  email?: string | null;
  nombre?: string;
}

export function getRolesLabels(t: TFunction): Record<RolUsuario, string> {
  return {
    gerente: t("configuracion.roles.gerente"),
    contabilidad: t("configuracion.roles.contabilidad"),
    ventas: t("configuracion.roles.ventas"),
    contador: t("configuracion.roles.contador"),
    cajero_vendedor: t("configuracion.roles.cajero_vendedor"),
    inventario: t("configuracion.roles.inventario"),
    rrhh: t("configuracion.roles.rrhh"),
    empleado: t("configuracion.roles.empleado"),
    empleado_general: t("configuracion.roles.empleado_general"),
  };
}