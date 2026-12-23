import "@hotwired/turbo-rails";
import "@rails/actiontext";
import "rhino-editor";
import "rhino-editor/exports/styles/trix.css";

import "chartkick/chart.js"

import "@rails/activestorage"
import * as ActiveStorage from "@rails/activestorage";
ActiveStorage.start();

import "./controllers";
import "./rhino/extend-editor.js";
import "./turbo-events";
import "./turbo-stream-actions";
