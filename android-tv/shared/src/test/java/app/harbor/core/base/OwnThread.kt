package app.harbor.core.base

import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.runBlocking
import java.util.concurrent.Executors

/**
 * A thread that stands for the one the screen is drawn on, and what a piece of work cost it. What it
 * allocates is the measure the tests go by: it is the same on a fast computer and a busy one.
 */
class OwnThread : AutoCloseable {
    private val pool = Executors.newSingleThreadExecutor()
    private val here = pool.asCoroutineDispatcher()

    class Cost(val bytes: Long, val cpuMs: Double, val wallMs: Double)

    fun <T> run(block: suspend () -> T): Pair<T, Cost> = runBlocking(here) {
        val bytes = allocated(); val cpu = cpu(); val wall = System.nanoTime()
        val r = block()
        r to Cost(allocated() - bytes, (cpu() - cpu) / 1e6, (System.nanoTime() - wall) / 1e6)
    }

    override fun close() { pool.shutdown() }

    // By name: Android's own classes, which the tests are compiled against, haven't got these.
    private companion object {
        private val bean: Any = Class.forName("java.lang.management.ManagementFactory").getMethod("getThreadMXBean").invoke(null)!!
        private val ofThread = Class.forName("com.sun.management.ThreadMXBean").getMethod("getThreadAllocatedBytes", Long::class.javaPrimitiveType)
        private val cpuOf = Class.forName("java.lang.management.ThreadMXBean").getMethod("getCurrentThreadCpuTime")
        fun allocated(): Long = ofThread.invoke(bean, Thread.currentThread().id) as Long
        fun cpu(): Long = cpuOf.invoke(bean) as Long
    }
}
