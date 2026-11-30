-- MoonTime MySQL schema (generated from app/models.py; mirrors ERD Figure 3.5)
CREATE DATABASE IF NOT EXISTS moontime CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE moontime;

CREATE TABLE user (
	user_id INTEGER NOT NULL AUTO_INCREMENT, 
	email VARCHAR(255) NOT NULL, 
	password_hash VARCHAR(255) NOT NULL, 
	name VARCHAR(100) NOT NULL, 
	age INTEGER, 
	avg_cycle_length INTEGER NOT NULL, 
	avg_period_length INTEGER NOT NULL, 
	profile_completed BOOL NOT NULL, 
	created_at DATETIME NOT NULL DEFAULT (now()), 
	PRIMARY KEY (user_id)
) ENGINE=InnoDB;

CREATE UNIQUE INDEX ix_user_email ON user (email);

CREATE TABLE community_post (
	post_id INTEGER NOT NULL AUTO_INCREMENT, 
	user_id INTEGER NOT NULL, 
	title VARCHAR(150) NOT NULL, 
	body TEXT NOT NULL, 
	anonymous BOOL NOT NULL, 
	likes INTEGER NOT NULL, 
	created_at DATETIME NOT NULL DEFAULT (now()), 
	PRIMARY KEY (post_id), 
	FOREIGN KEY(user_id) REFERENCES user (user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE INDEX ix_community_post_user_id ON community_post (user_id);

CREATE TABLE cycle_log (
	cycle_id INTEGER NOT NULL AUTO_INCREMENT, 
	user_id INTEGER NOT NULL, 
	start_date DATE NOT NULL, 
	end_date DATE, 
	cycle_length_days INTEGER, 
	period_duration_days INTEGER, 
	flow_intensity VARCHAR(20), 
	cycle_phase VARCHAR(20), 
	created_at DATETIME NOT NULL DEFAULT (now()), 
	PRIMARY KEY (cycle_id), 
	CONSTRAINT uq_cycle_user_start UNIQUE (user_id, start_date), 
	FOREIGN KEY(user_id) REFERENCES user (user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE INDEX ix_cycle_log_user_id ON cycle_log (user_id);

CREATE TABLE report (
	report_id INTEGER NOT NULL AUTO_INCREMENT, 
	user_id INTEGER NOT NULL, 
	date_range_start DATE, 
	date_range_end DATE, 
	format VARCHAR(10) NOT NULL, 
	include_symptoms BOOL NOT NULL, 
	include_predictions BOOL NOT NULL, 
	generated_at DATETIME NOT NULL DEFAULT (now()), 
	PRIMARY KEY (report_id), 
	FOREIGN KEY(user_id) REFERENCES user (user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE INDEX ix_report_user_id ON report (user_id);

CREATE TABLE daily_log (
	log_id INTEGER NOT NULL AUTO_INCREMENT, 
	cycle_id INTEGER, 
	user_id INTEGER NOT NULL, 
	log_date DATE NOT NULL, 
	pain_intensity INTEGER, 
	mood VARCHAR(30), 
	flow_intensity VARCHAR(20), 
	notes TEXT, 
	created_at DATETIME NOT NULL DEFAULT (now()), 
	updated_at DATETIME NOT NULL DEFAULT (now()), 
	PRIMARY KEY (log_id), 
	CONSTRAINT uq_daily_user_date UNIQUE (user_id, log_date), 
	FOREIGN KEY(cycle_id) REFERENCES cycle_log (cycle_id) ON DELETE SET NULL, 
	FOREIGN KEY(user_id) REFERENCES user (user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE INDEX ix_daily_log_user_id ON daily_log (user_id);

CREATE TABLE medical_summary (
	summary_id INTEGER NOT NULL AUTO_INCREMENT, 
	report_id INTEGER NOT NULL, 
	user_id INTEGER NOT NULL, 
	cycles_included INTEGER NOT NULL, 
	avg_cycle_length FLOAT, 
	cycle_length_sd FLOAT, 
	shortest_cycle INTEGER, 
	longest_cycle INTEGER, 
	avg_period_duration FLOAT, 
	avg_pain FLOAT, 
	top_symptoms VARCHAR(255), 
	irregular BOOL NOT NULL, 
	created_at DATETIME NOT NULL DEFAULT (now()), 
	PRIMARY KEY (summary_id), 
	UNIQUE (report_id), 
	FOREIGN KEY(report_id) REFERENCES report (report_id) ON DELETE CASCADE, 
	FOREIGN KEY(user_id) REFERENCES user (user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE INDEX ix_medical_summary_user_id ON medical_summary (user_id);

CREATE TABLE prediction (
	prediction_id INTEGER NOT NULL AUTO_INCREMENT, 
	user_id INTEGER NOT NULL, 
	cycle_id INTEGER, 
	prediction_start_date DATE NOT NULL, 
	prediction_end_date DATE NOT NULL, 
	ovulation_window_start DATE NOT NULL, 
	ovulation_window_end DATE NOT NULL, 
	predicted_cycle_length FLOAT NOT NULL, 
	uncertainty_days INTEGER NOT NULL, 
	confidence_score FLOAT NOT NULL, 
	method VARCHAR(40) NOT NULL, 
	generated_at DATETIME NOT NULL DEFAULT (now()), 
	PRIMARY KEY (prediction_id), 
	FOREIGN KEY(user_id) REFERENCES user (user_id) ON DELETE CASCADE, 
	FOREIGN KEY(cycle_id) REFERENCES cycle_log (cycle_id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE INDEX ix_prediction_user_id ON prediction (user_id);

CREATE TABLE symptom (
	symptom_id INTEGER NOT NULL AUTO_INCREMENT, 
	log_id INTEGER NOT NULL, 
	user_id INTEGER NOT NULL, 
	symptom_name VARCHAR(50) NOT NULL, 
	severity INTEGER NOT NULL, 
	logged_at DATETIME NOT NULL DEFAULT (now()), 
	PRIMARY KEY (symptom_id), 
	FOREIGN KEY(log_id) REFERENCES daily_log (log_id) ON DELETE CASCADE, 
	FOREIGN KEY(user_id) REFERENCES user (user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE INDEX ix_symptom_log_id ON symptom (log_id);
CREATE INDEX ix_symptom_user_id ON symptom (user_id);
