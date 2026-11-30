// Imported first from index.ts: ES module imports are evaluated before the importing
// module's body, so loading .env anywhere later would run after @actions/github has
// already read GITHUB_* into its context.
import {config} from 'dotenv'

config({quiet: true, override: false})
