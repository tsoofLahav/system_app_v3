# עמוד הבית — בר עבודה משותף למשימות, תצוגות ומסמכים

תוכנית מוסכמת, 26.12.2026. שמירת המסמך בקומיט נפרד קודמת למימוש.

## א. מעטפת ותיקונים
בר אחד פתוח בכל רגע, מעל כותרת הנושא, ללא הזזת המסמכים. שמירה על אזור בטוח בטלפון. מרווח עליון 4, ריפוד 6, כותרת עד 32 פיקסלים וסגירה נגישה בכל מצב. מעטפת זכוכית ואנימציה אחידות.
- Preview לסידור בכל נושא ולהבאה בבית. כרטיסים שקופים ומוקטנים בגובה 190 במחשב ו־165 בטלפון, סמן גרירה וללא עריכה.
- Editable לחלונות מידע מקושרים בנושאים ולהצגת מידע ומשימות בבית. חלונות מקור 260×260 בשורה אופקית, טיפוגרפיה וצבעי מקור, שם, אייקון ומעבר לעמוד המלא.
- גרירה בתוך בר הסידור משנה טיוטה. שחרור תקין על מסמך שומר את כל הטיוטה וסוגר בהצלחה. בכשל שומרים את הטיוטה לניסיון חוזר. שחרור לא תקין מבטל את הגרירה בלבד. הבאה ממשיכה לשמור ולסגור.
- הסרת ביקור משאירה את הגלילה פעילה גם אם כל המסמכים נכנסים בעמוד. יישור למיקום הקרוב והתאמה לפריסה החדשה. כפתור יציאה נשאר זמין. קיבוע בלחיצה, ביטול ב־Esc בלי שחזור ביקורים שהוסרו, יציאה בניווט או כשלא נותר מסמך.

## ב. פתיחת עמוד בבר
גרירת פריט משימות או תצוגות מהסרגל הצדדי לאזור התוכן של הבית בלבד. משוב צף עם שם ואייקון והדגשה עליונה עדינה. לחיצה רגילה פותחת עמוד מלא. במצב סידור צדדי הגרירה משנה סדר בלבד. תפריט הפריט במחשב ובטלפון כולל ״פתיחה בבר העליון״ ומנווט קודם לבית במידת הצורך.
פתיחה זמנית ללא עותק או קישור קבוע. החלפה אחרי שמירת עריכות ובירור שמירה או ביטול לטיוטת סידור. המסמכים נשארים נגישי עריכה.
מידע משתמש ב־BoardStore ובחלונות המקור כולל עריכה מעוצבת, קישורים, צבעים, הוספה, מחיקה וסידור. משימות מכבדות את הקיבוץ והסדר השמורים ומאפשרות עריכה וסידור.

## ג. מקורות משימות
TopicPresentationController מחזיק מצב ומזהה מקור מפורש. TaskViewStore טוען פריסות וחברויות במטמון נפרד לכל עמוד, משתמש ברשומות ובתורי שמירה משותפים ומגן מתגובות מאוחרות. ViewFrameTaskListBridge מקבל הקשר מקור של עמוד ומדור או נושא, ללא החלפת selectedView. עדכון ממוקד וסנכרון עם מסמכים. הקשר הסוכן כולל את הבית והבר ומקורותיו. שימוש בנתיבי API וכלי MCP קיימים ללא מיגרציה.

## ד. משימות עכשיו
שעון בבית בלבד עם נקודה כשיש עבודה. ActiveTaskWindows מסנן אוטומציות section_window מופעלות ופתוחות, מדורים קיימים ומשימות פעילות שאינן בארכיון. משימות משלימות לפי זמינות קיימת. קיבוץ לפי מדור עם שם ומעבר למקור. מיון לפי סיום קרוב, חסרי סיום בסוף, סדר עמודים ואז מדורים.
טעינת עמודי מקור רלוונטיים בלבד, עד ארבעה במקביל, זיהוי לפי עמוד ומפתח מדור. רענון בפול הקיים ובחזרה לאפליקציה, טעינה לחיווי גם כשהבר סגור. כשל במקור אחד לא מסתיר אחרים.
הוספה, עריכה, חשיבות, השלמה, דילוג, מחיקה באישור וסידור במדור בלבד. שימור סדר נסתר. הסרה אחרי שמירה מוצלחת, החזרה בכשל. החלון האחרון נעלם באנימציה קצרה. סיום זמן לא משנה משימות. אין לקטוע עריכה. מצב ריק ״אין כרגע משימות לביצוע״.

## ארכיטקטורה
```mermaid
flowchart TB
 Sidebar --> ViewDragPayload --> HomeDropTarget --> TopicPresentationController
 Sidebar --> OpenInTray --> TopicPresentationController
 TasksNowButton --> TopicPresentationController
 TopicPresentationController --> TopTray
 TopTray --> Preview --> FileTray
 TopTray --> Editable
 Editable --> TopicWindows & InformationBoardTray & TaskViewTray & TasksNowTray
 TopicWindows & InformationBoardTray & TaskViewTray & TasksNowTray --> HorizontalStrip --> WindowFrame
 WindowFrame --> InformationCard --> BoardStore
 WindowFrame --> TaskListSurface --> ViewFrameTaskListBridge --> TaskViewStore
 TasksNowTray --> ActiveTaskWindows --> TaskViewStore
 ActiveTaskWindows --> AutomationState
 TaskViewStore <--> AppState
 subgraph Flask
 BoardsAPI
 TasksAPI
 SectionWindowsAPI
 end
 BoardStore <-->|HTTP| BoardsAPI
 TaskViewStore <-->|HTTP| TasksAPI
 AutomationState <-->|HTTP| SectionWindowsAPI
 classDef added fill:#d8f3e5,stroke:#29996b,color:#123c2c
 class ViewDragPayload,HomeDropTarget,OpenInTray,TasksNowButton,TaskViewStore,ActiveTaskWindows,TasksNowTray,InformationBoardTray,TaskViewTray,Editable,Preview added
```

## ה. אימות ומסירה
בדיקות Flutter בעברית ובאנגלית, מחשב וטלפון. כניסה מהסרגל ומהתפריט, גודל והסתרת הכותרת, סנכרון עם המקור, בידוד מקורות, עריכות וסדר נסתר, חלונות זמן, כשל ורענון, סגירה אחרי גרירה והמשך גלילה. רגרסיה לקיצורים, אוטומציות ומסמכים. עדכון AREA.md, תרשימים ומפת המערכת. בניית Mac.
