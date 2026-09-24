CREATE TABLE import_rejections (
    job_id uuid NOT NULL REFERENCES import_jobs(id),
    row_number integer NOT NULL,
    reason text NOT NULL,
    raw_content text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (job_id, row_number)
);
