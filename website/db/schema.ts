import { integer, sqliteTable, text } from 'drizzle-orm/sqlite-core'

export const signups = sqliteTable('beta_signups', {
  email: text('email').primaryKey(),
  joined: integer('joined_at', { mode: 'timestamp' }).notNull(),
})
