package com.vpnmastery.vpn_mastery

import android.content.Context
import dalvik.system.DexClassLoader
import java.io.File
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Proxy

/**
 * AndroidLibXrayLite ≥ v26.8.20 is `libv2ray.Libv2ray`:
 * `initCoreEnv` + `newCoreController` + `CoreController.startLoop(json, tunFd)`.
 * The old `libXray.LibXray.invoke` JSON RPC is gone. filesDir may still hold a
 * previous `libxray.dex` — always refresh when the bundled version stamp changes.
 */
object LibXraySupport {
    private const val TAG = "LibXray"
    private const val ASSET_DEX = "libxray.dex"
    private const val CLASS_V2RAY = "libv2ray.Libv2ray"
    private const val CLASS_CALLBACK = "libv2ray.CoreCallbackHandler"

    class Loaded(
        val lib: Class<*>,
        val loader: ClassLoader,
        var controller: Any? = null,
    )

    fun datDir(context: Context): File =
        File(context.filesDir, "xray_dat").apply { mkdirs() }

    fun prepare(context: Context): File {
        val dir = datDir(context)
        GeodataSync.copyDat(context, dir)
        GeodataSync.bindXrayAssetEnv(dir)
        return dir
    }

    fun bundledVersion(context: Context): String =
        runCatching {
            context.assets.open("xray_core_version.txt").bufferedReader().use { it.readText().trim() }
        }.getOrNull()?.takeIf { it.isNotEmpty() } ?: "bundled"

    fun syncDex(context: Context): File {
        val dexDir = File(context.filesDir, "xray_dex").apply { mkdirs() }
        val dexFile = File(dexDir, ASSET_DEX)
        val stamp = File(dexDir, "libxray.stamp")
        val expected = bundledVersion(context)
        val mismatch = !dexFile.exists() ||
            dexFile.length() == 0L ||
            !stamp.exists() ||
            stamp.readText() != expected
        if (mismatch) {
            DiagLog.i(TAG, "refresh dex expected=$expected sizeWas=${dexFile.length()}")
            runCatching { dexFile.setWritable(true) }
            runCatching { dexFile.delete() }
            context.assets.open(ASSET_DEX).use { input ->
                dexFile.outputStream().use { output -> input.copyTo(output) }
            }
            stamp.writeText(expected)
        }
        if (!dexFile.setReadOnly()) {
            DiagLog.w(TAG, "setReadOnly failed for ${dexFile.absolutePath}")
        }
        return dexFile
    }

    fun load(context: Context, optName: String = "xray_opt"): Loaded {
        runCatching { File(context.codeCacheDir, ASSET_DEX).delete() }
        val dexFile = syncDex(context)
        val optDir = File(context.codeCacheDir, optName).apply { mkdirs() }
        val boot = ClassLoader.getSystemClassLoader()?.parent
            ?: context.classLoader.parent
        val loader = DexClassLoader(
            dexFile.absolutePath,
            optDir.absolutePath,
            context.applicationInfo.nativeLibraryDir,
            boot,
        )
        val lib = try {
            loader.loadClass(CLASS_V2RAY)
        } catch (t: Throwable) {
            throw IllegalStateException(
                "libv2ray.Libv2ray missing in ${dexFile.absolutePath} " +
                    "(${dexFile.length()}B). Reinstall so filesDir dex matches $CLASS_V2RAY",
                t,
            )
        }
        DiagLog.i(TAG, "loaded $CLASS_V2RAY from ${dexFile.absolutePath} (${dexFile.length()}B)")
        return Loaded(lib, loader)
    }

    fun bindGoEnv(context: Context, loaded: Loaded, datDir: File) {
        val path = datDir.absolutePath
        GeodataSync.bindXrayAssetEnv(datDir)
        runCatching {
            loaded.lib.getMethod("touch").invoke(null)
        }.onFailure {
            DiagLog.w(TAG, "touch failed: ${detail(it)}")
        }
        runCatching {
            val seq = loaded.loader.loadClass("go.Seq")
            seq.getMethod("setContext", Context::class.java).invoke(null, context.applicationContext)
            DiagLog.i(TAG, "go.Seq.setContext ok")
        }.onFailure {
            DiagLog.i(TAG, "go.Seq.setContext skipped: ${detail(it)}")
        }
        try {
            loaded.lib.getMethod("initCoreEnv", String::class.java, String::class.java)
                .invoke(null, path, "")
            DiagLog.i(TAG, "initCoreEnv($path) ok")
        } catch (t: Throwable) {
            throw IllegalStateException("initCoreEnv failed: ${detail(t)}", unwrap(t))
        }
        runCatching {
            val ver = loaded.lib.getMethod("checkVersionX").invoke(null) as? String
            DiagLog.i(TAG, "checkVersionX=$ver")
        }
    }

    fun startLoop(
        loaded: Loaded,
        xrayJson: String,
        onStatus: (String) -> Unit,
        tunFd: Int = 0,
    ): Any {
        val controller = startLoopDetached(loaded, xrayJson, onStatus, tunFd)
        loaded.controller = controller
        return controller
    }

    fun startLoopDetached(
        loaded: Loaded,
        xrayJson: String,
        onStatus: (String) -> Unit,
        tunFd: Int = 0,
    ): Any {
        val callbackIface = loaded.loader.loadClass(CLASS_CALLBACK)
        val callback = Proxy.newProxyInstance(
            loaded.loader,
            arrayOf(callbackIface),
        ) { _, method, args ->
            when (method.name) {
                "onEmitStatus" -> {
                    val msg = args?.getOrNull(1)?.toString().orEmpty()
                    if (msg.isNotBlank()) onStatus(msg)
                    0L
                }
                else -> 0L
            }
        }
        val controller = try {
            loaded.lib.getMethod("newCoreController", callbackIface).invoke(null, callback)
                ?: throw IllegalStateException("newCoreController returned null")
        } catch (t: Throwable) {
            throw IllegalStateException("newCoreController failed: ${detail(t)}", unwrap(t))
        }
        try {
            controller.javaClass
                .getMethod("startLoop", String::class.java, Integer.TYPE)
                .invoke(controller, xrayJson, tunFd)
        } catch (t: Throwable) {
            runCatching { controller.javaClass.getMethod("stopLoop").invoke(controller) }
            throw IllegalStateException("startLoop failed: ${detail(t)}", unwrap(t))
        }
        return controller
    }

    fun stopLoop(loaded: Loaded?) {
        val controller = loaded?.controller ?: return
        loaded.controller = null
        stopController(controller)
    }

    fun stopController(controller: Any?) {
        if (controller == null) return
        runCatching {
            controller.javaClass.getMethod("stopLoop").invoke(controller)
        }.onFailure {
            DiagLog.w(TAG, "stopLoop: ${detail(it)}")
        }
    }

    fun unwrap(t: Throwable): Throwable {
        var cur: Throwable = t
        while (cur is InvocationTargetException) {
            cur = cur.targetException ?: break
        }
        return cur
    }

    fun detail(t: Throwable): String {
        val u = unwrap(t)
        return "${u.javaClass.simpleName}: ${u.message}"
    }
}
