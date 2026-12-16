BEGIN;

ALTER TABLE public.account_deletion_requests
  ADD COLUMN request_notice_at timestamptz;

CREATE INDEX account_deletion_request_notice_idx
  ON public.account_deletion_requests (request_notice_at)
  WHERE state = 'queued' AND request_notice_at IS NOT NULL;

COMMIT;
