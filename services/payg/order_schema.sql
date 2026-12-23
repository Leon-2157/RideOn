CREATE TABLE IF NOT EXISTS payg_order_allocation (
  id TINYINT PRIMARY KEY
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS payg_order_heads (
  order_id VARCHAR(64) PRIMARY KEY,
  user_id VARCHAR(64) NOT NULL,
  attempt_id CHAR(36) NULL
) ENGINE=InnoDB DEFAULT CHARSET=ascii COLLATE=ascii_bin;

CREATE TABLE IF NOT EXISTS payg_order_attempts (
  id CHAR(36) PRIMARY KEY,
  reference_id VARCHAR(64) NOT NULL UNIQUE,
  order_id VARCHAR(64) NOT NULL,
  user_id VARCHAR(64) NOT NULL,
  order_version BIGINT NOT NULL,
  idempotency_key VARCHAR(128) NOT NULL,
  order_code VARCHAR(64) NOT NULL,
  service_type VARCHAR(32) NOT NULL,
  payment_method VARCHAR(16) NOT NULL,
  environment VARCHAR(8) NOT NULL,
  base_amount BIGINT NOT NULL,
  unique_code INT NOT NULL,
  payable_amount BIGINT NOT NULL,
  status VARCHAR(16) NOT NULL,
  created_at DATETIME(6) NOT NULL,
  expires_at DATETIME(6) NOT NULL,
  UNIQUE KEY intent (user_id, idempotency_key),
  KEY active_amount (payable_amount,status,expires_at),
  FOREIGN KEY (order_id) REFERENCES payg_order_heads(order_id)
) ENGINE=InnoDB DEFAULT CHARSET=ascii COLLATE=ascii_bin;

CREATE TABLE IF NOT EXISTS payg_order_replacements (
  attempt_id CHAR(36) PRIMARY KEY,
  payment_method ENUM('QRIS','CASH') NOT NULL,
  closed_at DATETIME(6) NOT NULL,
  FOREIGN KEY (attempt_id) REFERENCES payg_order_attempts(id)
) ENGINE=InnoDB DEFAULT CHARSET=ascii COLLATE=ascii_bin;

CREATE TABLE IF NOT EXISTS payg_order_events (
  event_id VARCHAR(128) PRIMARY KEY,
  attempt_id CHAR(36) NOT NULL,
  received_amount BIGINT NOT NULL,
  disposition VARCHAR(16) NOT NULL,
  received_at DATETIME(6) NOT NULL,
  delivery_count INT NOT NULL DEFAULT 0,
  next_delivery_at DATETIME(6) NOT NULL,
  ack_disposition VARCHAR(16) NULL,
  ack_at DATETIME(6) NULL,
  KEY ready (ack_at,next_delivery_at),
  FOREIGN KEY (attempt_id) REFERENCES payg_order_attempts(id)
) ENGINE=InnoDB DEFAULT CHARSET=ascii COLLATE=ascii_bin;

CREATE TABLE IF NOT EXISTS payg_order_simulated_refunds (
  event_id VARCHAR(128) PRIMARY KEY,
  refund_id CHAR(36) NOT NULL UNIQUE,
  refund_amount BIGINT NOT NULL,
  confirmed_at DATETIME(6) NOT NULL,
  FOREIGN KEY(event_id) REFERENCES payg_order_events(event_id)
) ENGINE=InnoDB DEFAULT CHARSET=ascii COLLATE=ascii_bin;

CREATE TABLE IF NOT EXISTS payg_order_refund_parts (
  idempotency_key VARCHAR(128) PRIMARY KEY,
  event_id VARCHAR(128) NOT NULL,
  refund_id CHAR(36) NOT NULL UNIQUE,
  refund_amount BIGINT NOT NULL,
  cumulative_amount BIGINT NOT NULL,
  confirmed_at DATETIME(6) NOT NULL,
  UNIQUE KEY refund_event (event_id,cumulative_amount),
  FOREIGN KEY(event_id) REFERENCES payg_order_events(event_id)
) ENGINE=InnoDB DEFAULT CHARSET=ascii COLLATE=ascii_bin;
