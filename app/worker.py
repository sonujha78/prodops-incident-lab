"""Background worker: marks queued orders as processed."""
import logging
import time

import store

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("worker")


def main():
    while True:
        try:
            job = store.cache.brpop(store.QUEUE, timeout=1)
            if job:
                order_id = int(job[1])
                store.query("UPDATE orders SET status = 'processed' WHERE id = %s", (order_id,))
                log.info("processed order %s", order_id)
        except Exception as exc:
            # A job popped just before a failure is lost; acceptable for this lab.
            log.error("worker error: %s", exc)
            time.sleep(2)


if __name__ == "__main__":
    main()
