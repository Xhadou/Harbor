package app.harbor.phone.downloads

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.annotation.RequiresApi
import app.harbor.core.base.tr
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadProgress
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val NOTICE = 4201
private const val OPEN = 4202
private const val JOB = 4201
private const val LOOK = 1_000L
/** A connection often comes back within this. */
private const val PATIENCE = 30_000L
private const val CHANNEL = "downloads"
private const val PAUSE = "app.harbor.phone.downloads.PAUSE"
private const val CANCEL = "app.harbor.phone.downloads.CANCEL"

/**
 * A user-started data transfer job from Android 14. Before it a foreground service of type dataSync, and a plain job
 * where that can't be: it waits for the network without holding the phone awake, and is let in from the background.
 */
object DownloadRunner {
    fun start(context: Context, downloads: PhoneDownloads) {
        val standing = downloads.standing
        if (!standing.busy) return
        if (Build.VERSION.SDK_INT >= 34) runCatching { schedule(context, downloads) }
        else if (standing == Standing.NeedsNetwork) later(context, downloads)
        // Refused from the background as of Android 12.
        else runCatching { context.startForegroundService(Intent(context, DownloadService::class.java)) }.onFailure { later(context, downloads) }
    }

    /** Before Android 14: begins once there is a network the downloads may use, also after a restart of the phone. */
    fun later(context: Context, downloads: PhoneDownloads) {
        val jobs = context.getSystemService(JobScheduler::class.java) ?: return
        val network = if (downloads.usesMobileData) JobInfo.NETWORK_TYPE_ANY else JobInfo.NETWORK_TYPE_UNMETERED
        if (jobs.getPendingJob(JOB)?.networkType == network) return
        runCatching {
            jobs.schedule(
                JobInfo.Builder(JOB, ComponentName(context, DownloadJob::class.java)).setRequiredNetworkType(network).setPersisted(true)
                    // Its time is limited; the next one goes on from the part.
                    .setBackoffCriteria(JobInfo.DEFAULT_INITIAL_BACKOFF_MILLIS, JobInfo.BACKOFF_POLICY_LINEAR).build(),
            )
        }
    }

    /** Whether it may use mobile data is part of what the job asks for. */
    fun restart(context: Context, downloads: PhoneDownloads) {
        context.getSystemService(JobScheduler::class.java)?.cancel(JOB)
        start(context, downloads)
    }

    @RequiresApi(34)
    private fun schedule(context: Context, downloads: PhoneDownloads) {
        val jobs = context.getSystemService(JobScheduler::class.java) ?: return
        if (jobs.getPendingJob(JOB) != null) return
        val network = NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        if (!downloads.usesMobileData) network.addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        jobs.schedule(
            JobInfo.Builder(JOB, ComponentName(context, DownloadJob::class.java))
                .setUserInitiated(true)
                .setRequiredNetwork(network.build())
                .setEstimatedNetworkBytes(JobInfo.NETWORK_BYTES_UNKNOWN.toLong(), JobInfo.NETWORK_BYTES_UNKNOWN.toLong())
                // Comes back after a restart of the phone; it is only there while something waits.
                .setPersisted(true)
                .build(),
        )
    }
}

/** How far all of it is, with pause and cancel. */
object DownloadNotice {
    private var shownAt = 0L

    private fun manager(context: Context): NotificationManager {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, tr("Downloads"), NotificationManager.IMPORTANCE_LOW))
        return manager
    }

    fun of(context: Context, downloads: PhoneDownloads): Notification {
        manager(context)
        val items = downloads.center.items().filter { it.status == DownloadItem.Status.downloading }
        val ratio = DownloadProgress.of(items)?.ratio
        fun act(action: String) = PendingIntent.getBroadcast(
            context, 0, Intent(context, DownloadActions::class.java).setAction(action), PendingIntent.FLAG_IMMUTABLE,
        )
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
        return Notification.Builder(context, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(tr("Downloading"))
            .setContentText(items.singleOrNull()?.name ?: items.size.toString())
            .setProgress(100, ((ratio ?: 0.0) * 100).toInt(), ratio == null)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open?.let { PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE) })
            .addAction(Notification.Action.Builder(null, tr("Pause"), act(PAUSE)).build())
            .addAction(Notification.Action.Builder(null, tr("Cancel"), act(CANCEL)).build())
            .build()
    }

    /** At most once a second: Android drops notifications that come faster. */
    @SuppressLint("MissingPermission", "NotificationPermission")
    fun update(context: Context) {
        val now = System.currentTimeMillis()
        if (!running || now - shownAt < 1000) return
        shownAt = now
        manager(context).notify(NOTICE, of(context, PhoneDownloads.get(context)))
    }

    /** A job or the service shows it now. */
    var running = false

    /** The runner is through. What only the app can bring on says so, unless it is open. */
    @SuppressLint("MissingPermission", "NotificationPermission")
    fun ended(context: Context, downloads: PhoneDownloads, standing: Standing) {
        running = false
        val all = manager(context)
        all.cancel(NOTICE)
        if (standing != Standing.NeedsApp || downloads.opened) return
        val waiting = downloads.center.items().filter { it.id in downloads.center.waiting.value }
        all.notify(
            OPEN,
            Notification.Builder(context, CHANNEL).setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle(waiting.singleOrNull()?.name ?: tr("Downloads")).setContentText(tr("Open Harbor to continue downloading."))
                .setAutoCancel(true).setOnlyAlertOnce(true)
                .setContentIntent(context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE) })
                .build(),
        )
    }

    fun opened(context: Context) { context.getSystemService(NotificationManager::class.java)?.cancel(OPEN) }
}

/** Until nothing is left that can come, and why. `patience`: how long it stands by while there is no network for them. */
internal suspend fun untilDone(downloads: PhoneDownloads, patience: Long = Long.MAX_VALUE, each: (Standing) -> Unit = {}): Standing {
    downloads.goOn()
    var held = 0L
    while (true) {
        val standing = downloads.standing
        each(standing)
        if (!standing.busy) return standing
        held = if (standing == Standing.NeedsNetwork) held + LOOK else 0
        if (held > patience) return standing
        delay(LOOK)
    }
}

@SuppressLint("SpecifyJobSchedulerIdRange")
class DownloadJob : JobService() {
    private var watching: Job? = null

    override fun onStartJob(params: JobParameters): Boolean {
        val downloads = PhoneDownloads.get(this)
        if (Build.VERSION.SDK_INT >= 34) setNotification(params, NOTICE, DownloadNotice.of(this, downloads), JOB_END_NOTIFICATION_POLICY_REMOVE)
        // The service has more time than a job, where Android lets it begin from here.
        else if (DownloadNotice.running || Build.VERSION.SDK_INT < 31 && runCatching { startForegroundService(Intent(this, DownloadService::class.java)) }.isSuccess) return false
        DownloadNotice.running = true
        watching = downloads.scope.launch {
            val standing = untilDone(downloads)
            DownloadNotice.ended(this@DownloadJob, downloads, standing)
            jobFinished(params, false)
        }
        return true
    }

    /** The network left, or the system wants the room: asked for again, and each goes on from its part. */
    override fun onStopJob(params: JobParameters): Boolean {
        watching?.cancel()
        val downloads = PhoneDownloads.get(this)
        DownloadNotice.ended(this, downloads, downloads.standing)
        return downloads.standing.busy
    }
}

class DownloadService : Service() {
    private var watching: Job? = null
    // A foreground service alone doesn't keep the phone awake once the screen is off (a job's own lock does).
    private val awake by lazy { getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Harbor:downloads").apply { setReferenceCounted(false) } }
    @Suppress("DEPRECATION")
    private val wifi by lazy {
        applicationContext.getSystemService(WifiManager::class.java).createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "Harbor:downloads").apply { setReferenceCounted(false) }
    }

    /** Only while something comes. It runs out by itself, should this ever fail to let go. */
    private fun stayAwake(on: Boolean) {
        if (on) { awake.acquire(60_000); if (!wifi.isHeld) wifi.acquire() }
        else { if (awake.isHeld) awake.release(); if (wifi.isHeld) wifi.release() }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val downloads = PhoneDownloads.get(this)
        val notice = DownloadNotice.of(this, downloads)
        try {
            if (Build.VERSION.SDK_INT >= 29) startForeground(NOTICE, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) else startForeground(NOTICE, notice)
        } catch (_: IllegalStateException) {
            // Begun again by Android after the process ended, which counts as from the background as of Android 12.
            DownloadRunner.later(this, downloads)
            stopSelf()
            return START_NOT_STICKY
        }
        DownloadNotice.running = true
        if (watching?.isActive != true) watching = downloads.scope.launch {
            val standing = untilDone(downloads, PATIENCE) { stayAwake(it == Standing.Comes) }
            stopForeground(STOP_FOREGROUND_REMOVE)
            DownloadNotice.ended(this@DownloadService, downloads, standing)
            if (standing == Standing.NeedsNetwork) DownloadRunner.later(this@DownloadService, downloads)
            stopSelf()
        }
        return START_STICKY
    }

    override fun onDestroy() {
        watching?.cancel()
        stayAwake(false)
        DownloadNotice.running = false
    }
}

class DownloadActions : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val center = PhoneDownloads.get(context).center
        for (d in center.items()) when (intent.action) {
            PAUSE -> center.pause(d.id)
            CANCEL -> center.cancel(d.id)
        }
    }
}

/** Before Android 14 the service is started again after a restart, if something waits; later the job comes back itself. */
class DownloadBoot : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED || Build.VERSION.SDK_INT >= 34) return
        PhoneDownloads.get(context).wake()
    }
}
