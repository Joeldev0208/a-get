"use client";

import { ReactNode, useEffect, useState } from "react";
import { usePathname, useRouter } from "next/navigation";
import { useTranslation } from "react-i18next";
import Sidebar from "@/components/layout/Sidebar";
import Navbar from "@/components/layout/Navbar";
import styles from "@/components/layout/layout.module.css";
import { buscarPerfilActual } from "@/lib/services/empresa";
import { puedeAccederRuta } from "@/lib/types/empresa";
import Loading from "@/components/ui/Loading";

const pageTitleKeys: Record<string, string> = {
  "/inicio": "dashboard.inicio",
  // RR.HH.
  "/rrhh/empleados": "dashboard.empleados",
  "/rrhh/departamentos": "dashboard.departamentos",
  "/rrhh/asistencia": "dashboard.asistencia",
  // Inventario
  "/inventario/productos": "dashboard.productos",
  "/inventario/csv": "dashboard.csv",
  // Ventas
  "/ventas/pos": "dashboard.pos",
  "/ventas/clientes": "dashboard.clientes",
  "/ventas/facturas": "dashboard.facturas",
  "/ventas/pagos": "dashboard.pagos",
  // Tareas
  "/tareas/proyectos": "dashboard.proyectos",
  "/tareas/tablero": "dashboard.kanban",
  // Configuración
  "/configuracion/empresa": "dashboard.miEmpresa",
  "/configuracion/usuarios": "dashboard.usuarios",
};

interface DashboardLayoutProps {
  children: ReactNode;
}

export default function DashboardLayout({ children }: DashboardLayoutProps) {
  const { t } = useTranslation();
  const pathname = usePathname();
  const router = useRouter();
  const [checking, setChecking] = useState(true);
  const [profileError, setProfileError] = useState(false);
  const title = t(pageTitleKeys[pathname] || "dashboard.ag");

  useEffect(() => {
    const verificarPerfil = async () => {
      try {
        const perfil = await buscarPerfilActual();
        if (!perfil) {
          router.replace("/login");
          return;
        }
        if (!puedeAccederRuta(perfil.rol, pathname)) {
          router.replace("/inicio");
          return;
        }
      } catch (err) {
        console.error("[Dashboard] Error verificando perfil:", err);
        setProfileError(true);
        return;
      } finally {
        setChecking(false);
      }
    };

    verificarPerfil();
  }, [pathname, router]);

  if (checking) return <Loading />;
  if (profileError) {
    return (
      <div role="alert" className="p-6 text-center text-sm text-red-700">
        No se pudo verificar tu perfil. Recarga la página para volver a intentarlo.
      </div>
    );
  }

  return (
    <div className={styles.dashboardLayout}>
      <Sidebar />
      <div className={styles.mainArea}>
        <Navbar title={title} />
        <main className={styles.pageContent}>{children}</main>
      </div>
    </div>
  );
}