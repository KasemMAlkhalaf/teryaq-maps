CREATE TABLE public.cache (
    key character varying(255) NOT NULL,
    value text NOT NULL,
    expiration bigint NOT NULL
);

CREATE TABLE public.cache_locks (
    key character varying(255) NOT NULL,
    owner character varying(255) NOT NULL,
    expiration bigint NOT NULL
);

CREATE TABLE public.drivers (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    company character varying(100),
    vehicle_make character varying(50) NOT NULL,
    vehicle_model character varying(50) NOT NULL,
    vehicle_color character varying(30) NOT NULL,
    plate_number character varying(30) NOT NULL,
    status character varying(20) DEFAULT 'pending'::character varying NOT NULL,
    approved_at timestamp(0) without time zone,
    is_online boolean DEFAULT false NOT NULL,
    lat numeric(10,7),
    lng numeric(10,7),
    location_updated_at timestamp(0) without time zone,
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone
);

CREATE SEQUENCE public.drivers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.drivers_id_seq OWNED BY public.drivers.id;

CREATE TABLE public.failed_jobs (
    id bigint NOT NULL,
    uuid character varying(255) NOT NULL,
    connection character varying(255) NOT NULL,
    queue character varying(255) NOT NULL,
    payload text NOT NULL,
    exception text NOT NULL,
    failed_at timestamp(0) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);

CREATE SEQUENCE public.failed_jobs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.failed_jobs_id_seq OWNED BY public.failed_jobs.id;

CREATE TABLE public.job_batches (
    id character varying(255) NOT NULL,
    name character varying(255) NOT NULL,
    total_jobs integer NOT NULL,
    pending_jobs integer NOT NULL,
    failed_jobs integer NOT NULL,
    failed_job_ids text NOT NULL,
    options text,
    cancelled_at integer,
    created_at integer NOT NULL,
    finished_at integer
);

CREATE TABLE public.jobs (
    id bigint NOT NULL,
    queue character varying(255) NOT NULL,
    payload text NOT NULL,
    attempts smallint NOT NULL,
    reserved_at integer,
    available_at integer NOT NULL,
    created_at integer NOT NULL
);

CREATE SEQUENCE public.jobs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.jobs_id_seq OWNED BY public.jobs.id;

CREATE TABLE public.migrations (
    id integer NOT NULL,
    migration character varying(255) NOT NULL,
    batch integer NOT NULL
);

CREATE SEQUENCE public.migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.migrations_id_seq OWNED BY public.migrations.id;

CREATE TABLE public.password_reset_tokens (
    phone character varying(20) NOT NULL,
    token character varying(255) NOT NULL,
    created_at timestamp(0) without time zone
);

CREATE TABLE public.personal_access_tokens (
    id bigint NOT NULL,
    tokenable_type character varying(255) NOT NULL,
    tokenable_id bigint NOT NULL,
    name text NOT NULL,
    token character varying(64) NOT NULL,
    abilities text,
    last_used_at timestamp(0) without time zone,
    expires_at timestamp(0) without time zone,
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone
);

CREATE SEQUENCE public.personal_access_tokens_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.personal_access_tokens_id_seq OWNED BY public.personal_access_tokens.id;

CREATE TABLE public.rides (
    id bigint NOT NULL,
    rider_id bigint NOT NULL,
    driver_id bigint,
    status character varying(20) DEFAULT 'requested'::character varying NOT NULL,
    pickup_lat numeric(10,7) NOT NULL,
    pickup_lng numeric(10,7) NOT NULL,
    pickup_label character varying(200) NOT NULL,
    dropoff_lat numeric(10,7) NOT NULL,
    dropoff_lng numeric(10,7) NOT NULL,
    dropoff_label character varying(200) NOT NULL,
    distance_m integer NOT NULL,
    duration_s integer NOT NULL,
    fare integer NOT NULL,
    accepted_at timestamp(0) without time zone,
    arrived_at timestamp(0) without time zone,
    started_at timestamp(0) without time zone,
    completed_at timestamp(0) without time zone,
    cancelled_at timestamp(0) without time zone,
    cancelled_by character varying(20),
    rating smallint,
    rating_comment character varying(500),
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone,
    payment_method character varying(20) DEFAULT 'cash'::character varying NOT NULL,
    payment_status character varying(20),
    payment_reference character varying(40)
);

CREATE SEQUENCE public.rides_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.rides_id_seq OWNED BY public.rides.id;

CREATE TABLE public.sessions (
    id character varying(255) NOT NULL,
    user_id bigint,
    ip_address character varying(45),
    user_agent text,
    payload text NOT NULL,
    last_activity integer NOT NULL
);

CREATE TABLE public.settings (
    key character varying(255) NOT NULL,
    value json NOT NULL,
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone
);

CREATE TABLE public.transit_departures (
    id bigint NOT NULL,
    line_id bigint NOT NULL,
    departs_at time(0) without time zone NOT NULL,
    days json,
    price integer,
    seats smallint,
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone
);

CREATE SEQUENCE public.transit_departures_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.transit_departures_id_seq OWNED BY public.transit_departures.id;

CREATE TABLE public.transit_line_stops (
    id bigint NOT NULL,
    line_id bigint NOT NULL,
    stop_id bigint NOT NULL,
    "position" smallint NOT NULL,
    minutes_from_start smallint NOT NULL,
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone
);

CREATE SEQUENCE public.transit_line_stops_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.transit_line_stops_id_seq OWNED BY public.transit_line_stops.id;

CREATE TABLE public.transit_lines (
    id bigint NOT NULL,
    name character varying(150) NOT NULL,
    code character varying(20),
    type character varying(20) NOT NULL,
    operator character varying(100),
    color character varying(9) DEFAULT '#0B7A6E'::character varying NOT NULL,
    fare integer NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone,
    shape json,
    source character varying(100)
);

CREATE SEQUENCE public.transit_lines_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.transit_lines_id_seq OWNED BY public.transit_lines.id;

CREATE TABLE public.transit_stops (
    id bigint NOT NULL,
    name character varying(120) NOT NULL,
    city character varying(60) NOT NULL,
    lat numeric(10,7) NOT NULL,
    lng numeric(10,7) NOT NULL,
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone
);

CREATE SEQUENCE public.transit_stops_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.transit_stops_id_seq OWNED BY public.transit_stops.id;

CREATE TABLE public.transit_vehicles (
    id bigint NOT NULL,
    line_id bigint,
    plate_number character varying(30) NOT NULL,
    type character varying(20) NOT NULL,
    capacity smallint DEFAULT '14'::smallint NOT NULL,
    tracker_token_hash character varying(64),
    lat numeric(10,7),
    lng numeric(10,7),
    speed_kmh double precision,
    location_updated_at timestamp(0) without time zone,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone
);

CREATE SEQUENCE public.transit_vehicles_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.transit_vehicles_id_seq OWNED BY public.transit_vehicles.id;

CREATE TABLE public.users (
    id bigint NOT NULL,
    name character varying(255) NOT NULL,
    phone character varying(20) NOT NULL,
    phone_verified_at timestamp(0) without time zone,
    password character varying(255) NOT NULL,
    remember_token character varying(100),
    created_at timestamp(0) without time zone,
    updated_at timestamp(0) without time zone,
    is_admin boolean DEFAULT false NOT NULL,
    suspended_at timestamp(0) without time zone,
    suspension_reason character varying(255)
);

CREATE SEQUENCE public.users_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.users_id_seq OWNED BY public.users.id;

ALTER TABLE ONLY public.drivers ALTER COLUMN id SET DEFAULT nextval('public.drivers_id_seq'::regclass);

ALTER TABLE ONLY public.failed_jobs ALTER COLUMN id SET DEFAULT nextval('public.failed_jobs_id_seq'::regclass);

ALTER TABLE ONLY public.jobs ALTER COLUMN id SET DEFAULT nextval('public.jobs_id_seq'::regclass);

ALTER TABLE ONLY public.migrations ALTER COLUMN id SET DEFAULT nextval('public.migrations_id_seq'::regclass);

ALTER TABLE ONLY public.personal_access_tokens ALTER COLUMN id SET DEFAULT nextval('public.personal_access_tokens_id_seq'::regclass);

ALTER TABLE ONLY public.rides ALTER COLUMN id SET DEFAULT nextval('public.rides_id_seq'::regclass);

ALTER TABLE ONLY public.transit_departures ALTER COLUMN id SET DEFAULT nextval('public.transit_departures_id_seq'::regclass);

ALTER TABLE ONLY public.transit_line_stops ALTER COLUMN id SET DEFAULT nextval('public.transit_line_stops_id_seq'::regclass);

ALTER TABLE ONLY public.transit_lines ALTER COLUMN id SET DEFAULT nextval('public.transit_lines_id_seq'::regclass);

ALTER TABLE ONLY public.transit_stops ALTER COLUMN id SET DEFAULT nextval('public.transit_stops_id_seq'::regclass);

ALTER TABLE ONLY public.transit_vehicles ALTER COLUMN id SET DEFAULT nextval('public.transit_vehicles_id_seq'::regclass);

ALTER TABLE ONLY public.users ALTER COLUMN id SET DEFAULT nextval('public.users_id_seq'::regclass);

ALTER TABLE ONLY public.cache_locks
    ADD CONSTRAINT cache_locks_pkey PRIMARY KEY (key);

ALTER TABLE ONLY public.cache
    ADD CONSTRAINT cache_pkey PRIMARY KEY (key);

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_plate_number_unique UNIQUE (plate_number);

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_user_id_unique UNIQUE (user_id);

ALTER TABLE ONLY public.failed_jobs
    ADD CONSTRAINT failed_jobs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.failed_jobs
    ADD CONSTRAINT failed_jobs_uuid_unique UNIQUE (uuid);

ALTER TABLE ONLY public.job_batches
    ADD CONSTRAINT job_batches_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.jobs
    ADD CONSTRAINT jobs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.migrations
    ADD CONSTRAINT migrations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.password_reset_tokens
    ADD CONSTRAINT password_reset_tokens_pkey PRIMARY KEY (phone);

ALTER TABLE ONLY public.personal_access_tokens
    ADD CONSTRAINT personal_access_tokens_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.personal_access_tokens
    ADD CONSTRAINT personal_access_tokens_token_unique UNIQUE (token);

ALTER TABLE ONLY public.rides
    ADD CONSTRAINT rides_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT sessions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.settings
    ADD CONSTRAINT settings_pkey PRIMARY KEY (key);

ALTER TABLE ONLY public.transit_departures
    ADD CONSTRAINT transit_departures_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.transit_line_stops
    ADD CONSTRAINT transit_line_stops_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.transit_lines
    ADD CONSTRAINT transit_lines_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.transit_stops
    ADD CONSTRAINT transit_stops_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.transit_vehicles
    ADD CONSTRAINT transit_vehicles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.transit_vehicles
    ADD CONSTRAINT transit_vehicles_plate_number_unique UNIQUE (plate_number);

ALTER TABLE ONLY public.transit_vehicles
    ADD CONSTRAINT transit_vehicles_tracker_token_hash_unique UNIQUE (tracker_token_hash);

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_phone_unique UNIQUE (phone);

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);

CREATE INDEX cache_expiration_index ON public.cache USING btree (expiration);

CREATE INDEX cache_locks_expiration_index ON public.cache_locks USING btree (expiration);

CREATE INDEX drivers_status_index ON public.drivers USING btree (status);

CREATE INDEX failed_jobs_connection_queue_failed_at_index ON public.failed_jobs USING btree (connection, queue, failed_at);

CREATE INDEX jobs_queue_index ON public.jobs USING btree (queue);

CREATE INDEX personal_access_tokens_expires_at_index ON public.personal_access_tokens USING btree (expires_at);

CREATE INDEX personal_access_tokens_tokenable_type_tokenable_id_index ON public.personal_access_tokens USING btree (tokenable_type, tokenable_id);

CREATE INDEX rides_driver_id_status_index ON public.rides USING btree (driver_id, status);

CREATE INDEX rides_payment_reference_index ON public.rides USING btree (payment_reference);

CREATE INDEX rides_rider_id_status_index ON public.rides USING btree (rider_id, status);

CREATE INDEX rides_status_index ON public.rides USING btree (status);

CREATE INDEX sessions_last_activity_index ON public.sessions USING btree (last_activity);

CREATE INDEX sessions_user_id_index ON public.sessions USING btree (user_id);

CREATE INDEX transit_line_stops_line_id_position_index ON public.transit_line_stops USING btree (line_id, "position");

CREATE INDEX transit_lines_type_index ON public.transit_lines USING btree (type);

CREATE INDEX transit_stops_city_index ON public.transit_stops USING btree (city);

CREATE INDEX transit_stops_lat_lng_index ON public.transit_stops USING btree (lat, lng);

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_user_id_foreign FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.rides
    ADD CONSTRAINT rides_driver_id_foreign FOREIGN KEY (driver_id) REFERENCES public.drivers(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.rides
    ADD CONSTRAINT rides_rider_id_foreign FOREIGN KEY (rider_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.transit_departures
    ADD CONSTRAINT transit_departures_line_id_foreign FOREIGN KEY (line_id) REFERENCES public.transit_lines(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.transit_line_stops
    ADD CONSTRAINT transit_line_stops_line_id_foreign FOREIGN KEY (line_id) REFERENCES public.transit_lines(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.transit_line_stops
    ADD CONSTRAINT transit_line_stops_stop_id_foreign FOREIGN KEY (stop_id) REFERENCES public.transit_stops(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.transit_vehicles
    ADD CONSTRAINT transit_vehicles_line_id_foreign FOREIGN KEY (line_id) REFERENCES public.transit_lines(id) ON DELETE SET NULL;

-- The Laravel migrations this schema equals, so the Laravel app (kept for rollback) sees them as run.
INSERT INTO public.migrations (migration, batch) VALUES
    ('0001_01_01_000000_create_users_table', 1),
    ('0001_01_01_000001_create_cache_table', 1),
    ('0001_01_01_000002_create_jobs_table', 1),
    ('2026_11_13_092404_create_personal_access_tokens_table', 1),
    ('2026_11_13_120000_create_taxi_tables', 1),
    ('2026_11_13_150000_add_admin_and_settings', 1),
    ('2026_11_13_170000_create_transit_tables', 1),
    ('2026_11_15_100000_add_shape_to_transit_lines', 1),
    ('2026_11_20_100000_add_payment_to_rides', 1);
