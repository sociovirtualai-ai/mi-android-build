// Configuracion de Capacitor para Mi Socio Virtual. La version sale de version.json (la misma para Android y iPhone).
// Esto es una fuente: `cap sync` la resuelve y la copia a android/app/src/main/assets/capacitor.config.json.
const v = require('./version.json');

module.exports = {
  appId: 'ai.sociovirtual.mi',
  appName: 'Mi Socio Virtual',
  webDir: 'www',
  server: {
    // La app es la web remota (D-1858): cada deploy de la web llega a la app sin tienda.
    url: 'https://mi.sociovirtual.ai/tiago/',
    cleartext: false,
  },
  android: {
    // Senal 1 que la web reconoce de la app (la 2 es window.svAndroid, que pone MainActivity). Igual que android-mi.
    appendUserAgent: `SocioVirtualClientesAndroid/${v.version}`,
    // Apagado en el release; la prueba lo prende re-empaquetando solo este archivo (ci/medir-release.sh).
    webContentsDebuggingEnabled: false,
    allowMixedContent: false,
  },
  ios: {
    // Senal 1 que la web reconoce de la app (la 2 es window.svIphone, que pone la camara nativa de ios/App/App/Controlador.swift). Igual que iphone-mi: SocioVirtualClientesiPhone/<version>.
    // La app beta (CANAL=beta, ver TESTFLIGHT-PRUEBA.md) agrega ademas MiSocioB/<version>: la web nueva se le sirve solo a ella. La de la tienda no la lleva.
    appendUserAgent: `SocioVirtualClientesiPhone/${v.version}` + (process.env.CANAL === 'beta' ? ` MiSocioB/${v.version}` : ''),
    // La web es la que respeta la muesca y la barra de abajo con env(safe-area-inset-*): el WKWebView no se ajusta solo (como en iphone-mi).
    contentInset: 'never',
    // El push, Face ID, la Live Activity y la barra son el Swift de iphone-mi (puente svIphone), no plugins: ninguno entra al proyecto de iPhone. Los plugins del package.json son los de Android.
    includePlugins: [],
    // AppDelegado (Actividad.swift) es el delegado de avisos de iPhone y sabe abrir el chat del aviso tocado: Capacitor no se lo pisa.
    handleApplicationNotifications: false,
    limitsNavigationsToAppBoundDomains: false,
    scrollEnabled: true,
    allowsLinkPreview: true,
    // Solo en Debug la cascara pone isInspectable (Controlador.swift): el release no se deja inspeccionar.
    webContentsDebuggingEnabled: false,
  },
  plugins: {
    // Sin pantalla de arranque de Capacitor: queda la del sistema (isotipo sobre el fondo del tema) hasta el primer cuadro, como android-mi.
    SplashScreen: { launchAutoHide: true, launchShowDuration: 0 },
    // El area segura y el teclado los resuelve MainActivity (como android-mi); Capacitor no inyecta variables CSS ni toca el padding.
    SystemBars: { insetsHandling: 'disable' },
  },
};
