-- One acknowledgement per account, shared by every client of this installation.
CREATE TABLE account_guide_dismissal (
  user_id text PRIMARY KEY REFERENCES "user"(id) ON DELETE CASCADE
);
-- People who already participated can open the guide from their profile.
INSERT INTO account_guide_dismissal(user_id)
SELECT DISTINCT user_id FROM beta_rules_acceptance;
