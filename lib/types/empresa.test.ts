import { describe, expect, it } from "vitest";
import { esRolEmpleado, puedeAccederRuta, tieneAccesoModulo } from "./empresa";

describe("role access", () => {
  it("keeps legacy assignments with their equivalent permissions", () => {
    expect(tieneAccesoModulo("contador", "pagos")).toBe(
      tieneAccesoModulo("contabilidad", "pagos")
    );
    expect(tieneAccesoModulo("cajero_vendedor", "pos")).toBe(
      tieneAccesoModulo("ventas", "pos")
    );
    expect(tieneAccesoModulo("empleado_general", "tareas")).toBe(
      tieneAccesoModulo("empleado", "tareas")
    );
  });

  it("limits each role to the confirmed modules", () => {
    expect(tieneAccesoModulo("rrhh", "tareas")).toBe(true);
    expect(tieneAccesoModulo("rrhh", "pagos")).toBe(false);
    expect(tieneAccesoModulo("contabilidad", "clientes")).toBe(false);
    expect(tieneAccesoModulo("inventario", "inventario")).toBe(true);
    expect(tieneAccesoModulo("inventario", "pos")).toBe(false);
    expect(tieneAccesoModulo("empleado", "usuarios")).toBe(false);
  });

  it("guards direct navigation as well as sidebar links", () => {
    expect(puedeAccederRuta("ventas", "/ventas/pos")).toBe(true);
    expect(puedeAccederRuta("ventas", "/ventas/pagos")).toBe(false);
    expect(puedeAccederRuta("empleado", "/tareas/proyectos")).toBe(true);
    expect(puedeAccederRuta("empleado", "/tareas/tablero")).toBe(false);
    expect(puedeAccederRuta("empleado", "/rrhh/empleados")).toBe(false);
    expect(puedeAccederRuta("gerente", "/configuracion/usuarios")).toBe(true);
  });

  it("recognizes both current and legacy employee roles", () => {
    expect(esRolEmpleado("empleado")).toBe(true);
    expect(esRolEmpleado("empleado_general")).toBe(true);
    expect(esRolEmpleado("rrhh")).toBe(false);
  });
});
